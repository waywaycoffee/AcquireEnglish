"""批量补齐 word_atlas 词图发音音频（uk / us / ex）。

数据源优先级：
  1. edge-tts 神经语音（uk = en-GB、us = en-US、例句 ex = en-US），默认
  2. dictionaryapi.dev 原生录音（--use-dictionary 才尝试；目前其媒体域对
     大陆链路返回 403，实测不可用，只保留代码路径备用）

用法（在 ECS 上、加载 services/api/.env 的 OSS 凭据后运行）：
  python fill_word_atlas_audio.py --dry-run                 # 只统计缺口
  python fill_word_atlas_audio.py --limit 20 --kinds uk,us  # 试跑
  python fill_word_atlas_audio.py --workers 4               # 全量（可中断续跑）

设计要点：
  * 目标 key 直接取自 JSON 里的 audioUk/audioUs/audioEx 的 URL 路径，
    不自己拼文件名，避免多词词条（day off 等）命名不一致。
  * 已存在的 OSS 对象一律跳过（先列目录再算差集），可反复执行。
  * 每条成功后立刻落 manifest（jsonl）并上传，进程中断不会重复烧钱。
  * 下载/合成结果都做 mp3 头 + 体积校验，坏文件不写 OSS。
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import sys
import time
from pathlib import Path
from typing import Iterable

import oss2
import requests

AUDIO_MARK = "/media/misc/word_atlas/audio/"
DICT_API = "https://api.dictionaryapi.dev/api/v2/entries/en/{}"
DEFAULT_VOICES = {
    "uk": "en-GB-RyanNeural",
    "us": "en-US-GuyNeural",
    "ex": "en-US-AriaNeural",
}
KIND_FIELD = {"uk": "audioUk", "us": "audioUs", "ex": "audioEx"}
MANIFEST_NAME = "word_atlas_audio_fill.jsonl"


# ---------------------------------------------------------------- env / oss
def load_env(path: Path) -> dict[str, str]:
    data: dict[str, str] = {}
    if not path.exists():
        return data
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        data[key.strip()] = value.strip().strip('"').strip("'")
    return data


def oss_bucket(env: dict[str, str]) -> oss2.Bucket:
    endpoint = env.get("OSS_ENDPOINT") or "oss-cn-guangzhou.aliyuncs.com"
    region = env.get("OSS_REGION") or "cn-guangzhou"
    auth = oss2.AuthV4(
        env["OSS_ACCESS_KEY_ID"].strip(),
        env["OSS_ACCESS_KEY_SECRET"].strip(),
    )
    return oss2.Bucket(auth, f"https://{endpoint}", env["OSS_BUCKET"], region=region)


def list_existing(bucket: oss2.Bucket, prefix: str) -> set[str]:
    keys: set[str] = set()
    for obj in oss2.ObjectIterator(bucket, prefix=prefix, max_keys=1000):
        keys.add(obj.key)
    return keys


# ---------------------------------------------------------------- atlas 词条
def load_entries(paths: Iterable[Path]) -> dict[str, dict]:
    entries: dict[str, dict] = {}
    for path in paths:
        doc = json.loads(path.read_text(encoding="utf-8"))
        for entry in doc.get("words", []):
            word = str(entry.get("word") or "").strip()
            if not word:
                continue
            entries.setdefault(word.lower(), entry)
    return entries


def key_from_url(url: str, prefix: str = "media") -> str | None:
    """URL → OSS key；prefix 取 OSS_KEY_PREFIX（线上是 media）。"""
    if not url or AUDIO_MARK not in url:
        return None
    tail = url.split(AUDIO_MARK, 1)[1].split("?", 1)[0]
    base = f"misc/word_atlas/audio/{tail}"
    return f"{prefix}/{base}" if prefix else base


# ---------------------------------------------------------------- 音源
def valid_mp3(blob: bytes) -> bool:
    if len(blob) < 2000:
        return False
    head = blob[:3]
    if head == b"ID3":
        return True
    return len(blob) > 1 and blob[0] == 0xFF and (blob[1] & 0xE0) == 0xE0


def dict_audio(word: str, kind: str, session: requests.Session) -> bytes | None:
    """dictionaryapi.dev 的原生录音；只认文件名带 -uk / -us 的条目。"""
    try:
        resp = session.get(DICT_API.format(requests.utils.quote(word)), timeout=12)
        if resp.status_code != 200:
            return None
        payload = resp.json()
    except Exception:
        return None
    if not isinstance(payload, list):
        return None
    want = f"-{kind}.mp3"
    for entry in payload[:3]:
        for phonetic in entry.get("phonetics") or []:
            audio = str(phonetic.get("audio") or "")
            if not audio.endswith(want):
                continue
            try:
                got = session.get(audio, timeout=15)
            except Exception:
                continue
            if got.status_code == 200 and valid_mp3(got.content):
                return got.content
    return None


async def edge_audio(text: str, voice: str, out: Path) -> bytes | None:
    import edge_tts

    try:
        await edge_tts.Communicate(text, voice).save(str(out))
    except Exception:
        return None
    if not out.exists():
        return None
    blob = out.read_bytes()
    return blob if valid_mp3(blob) else None


# ---------------------------------------------------------------- 主流程
def build_tasks(entries: dict[str, dict], kinds: list[str], existing: set[str], prefix: str) -> list[dict]:
    tasks: list[dict] = []
    for word, entry in entries.items():
        for kind in kinds:
            key = key_from_url(str(entry.get(KIND_FIELD[kind]) or ""), prefix)
            if not key or key in existing:
                continue
            text = str(entry.get("example") or "").strip() if kind == "ex" else word
            if not text:
                continue
            tasks.append({"word": word, "kind": kind, "key": key, "text": text})
    tasks.sort(key=lambda t: (t["kind"], t["word"]))
    return tasks


async def run(args) -> int:
    api_dir = Path(args.api_dir).resolve()
    env = load_env(api_dir / ".env")
    if not env.get("OSS_ACCESS_KEY_ID"):
        print("缺少 OSS_ACCESS_KEY_ID，无法上传", file=sys.stderr)
        return 2

    atlas_dir = api_dir / "data" / "syllabus"
    paths = sorted(atlas_dir.glob("word_atlas*.json"))
    if not paths:
        print(f"{atlas_dir} 下没有 word_atlas*.json", file=sys.stderr)
        return 2
    entries = load_entries(paths)
    kinds = [k.strip() for k in args.kinds.split(",") if k.strip()]

    bucket = oss_bucket(env)
    prefix = (env.get("OSS_KEY_PREFIX") or "media").strip("/")
    existing: set[str] = set()
    for kind in kinds:
        existing |= list_existing(bucket, f"{prefix}/misc/word_atlas/audio/{kind}/")
    tasks = build_tasks(entries, kinds, existing, prefix)

    print(f"词条 {len(entries)}，已有对象 {len(existing)}，待补 {len(tasks)} 条")
    for kind in kinds:
        print(f"  {kind}: {sum(1 for t in tasks if t['kind'] == kind)}")
    if args.dry_run:
        sample = {}
        for task in tasks:
            sample.setdefault(task["kind"], []).append(task["word"])
        for kind, words in sample.items():
            print(f"  {kind} 示例: {', '.join(words[:8])}")
        return 0
    if args.limit:
        tasks = tasks[: args.limit]

    manifest = Path(args.manifest)
    done: set[str] = set()
    if manifest.exists():
        for line in manifest.read_text(encoding="utf-8").splitlines():
            try:
                done.add(json.loads(line)["key"])
            except Exception:
                continue
    tasks = [t for t in tasks if t["key"] not in done]
    print(f"续跑过滤后实际处理 {len(tasks)} 条")

    tmpdir = Path(args.tmpdir)
    tmpdir.mkdir(parents=True, exist_ok=True)
    session = requests.Session()
    session.headers["User-Agent"] = "AcquireEnglish/word-atlas-audio"
    sem = asyncio.Semaphore(max(1, args.workers))
    stats = {"dict": 0, "edge": 0, "fail": 0, "bytes": 0}
    started = time.time()
    manifest.parent.mkdir(parents=True, exist_ok=True)
    mf = manifest.open("a", encoding="utf-8")

    async def one(index: int, task: dict) -> None:
        async with sem:
            kind, word = task["kind"], task["word"]
            blob: bytes | None = None
            source = "edge"
            if kind in ("uk", "us") and args.use_dictionary:
                blob = await asyncio.to_thread(dict_audio, word, kind, session)
                if blob:
                    source = "dict"
            if blob is None:
                out = tmpdir / f"{kind}-{re.sub(r'[^a-z0-9]+', '_', word)}.mp3"
                blob = await edge_audio(task["text"], args.voice.get(kind, DEFAULT_VOICES[kind]), out)
                if out.exists():
                    out.unlink(missing_ok=True)
            if blob is None:
                stats["fail"] += 1
                print(f"[fail] {kind} {word}", flush=True)
                return
            try:
                await asyncio.to_thread(
                    bucket.put_object, task["key"], blob,
                    headers={"Content-Type": "audio/mpeg", "Cache-Control": "public, max-age=86400"},
                )
            except Exception as exc:  # 网络抖动：记失败，下次续跑
                stats["fail"] += 1
                print(f"[fail] {kind} {word} upload {type(exc).__name__}", flush=True)
                return
            stats[source] += 1
            stats["bytes"] += len(blob)
            mf.write(json.dumps({"key": task["key"], "word": word, "kind": kind,
                                 "source": source, "bytes": len(blob)}, ensure_ascii=False) + "\n")
            mf.flush()
            total = stats["dict"] + stats["edge"]
            if total % 50 == 0:
                rate = total / max(1.0, time.time() - started)
                print(f"[{total}/{len(tasks)}] {rate:.1f}/s dict={stats['dict']} "
                      f"edge={stats['edge']} fail={stats['fail']}", flush=True)

    await asyncio.gather(*(one(i, t) for i, t in enumerate(tasks)))
    mf.close()
    elapsed = time.time() - started
    print(f"完成 {stats['dict'] + stats['edge']} 条（词典 {stats['dict']} / TTS {stats['edge']}），"
          f"失败 {stats['fail']}，{stats['bytes'] / 1e6:.1f}MB，用时 {elapsed:.0f}s")
    return 0 if stats["fail"] == 0 else 1


def main() -> None:
    parser = argparse.ArgumentParser(description="批量补齐词图发音音频")
    parser.add_argument("--api-dir", default="/opt/acquireenglish/services/api")
    parser.add_argument("--kinds", default="uk,us,ex")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--use-dictionary", action="store_true",
                        help="尝试词典原生录音（当前被 403 拦截，默认关闭）")
    parser.add_argument("--voice-uk", default=DEFAULT_VOICES["uk"])
    parser.add_argument("--voice-us", default=DEFAULT_VOICES["us"])
    parser.add_argument("--voice-ex", default=DEFAULT_VOICES["ex"])
    parser.add_argument("--manifest", default="/opt/acquireenglish/tmp/word_atlas_audio_fill.jsonl")
    parser.add_argument("--tmpdir", default="/opt/acquireenglish/tmp/word_atlas_audio")
    args = parser.parse_args()
    args.voice = {"uk": args.voice_uk, "us": args.voice_us, "ex": args.voice_ex}
    sys.exit(asyncio.run(run(args)))


if __name__ == "__main__":
    main()
