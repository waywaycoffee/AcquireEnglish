#!/usr/bin/env python3
"""Generate TapBook magazine audio with DashScope CosyVoice (e.g. xunanchuan_v3.1).

Produces the same book.json audio fields as tools/tapbook/scripts/generate_audio.py.
Word timings are approximated from MP3 duration (CosyVoice has no Edge WordBoundary).
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import re
import shutil
import string
import subprocess
import sys
import time
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
API_ROOT = ROOT / "services" / "api"
DEFAULT_VOICE = "xunanchuan_v3.1"
TOKEN_RE = re.compile(r"[^\W_]+(?:[’'][^\W_]+)*(?:-[^\W_]+)*", re.UNICODE)
WORD_EDGE_PUNCTUATION = string.punctuation + "“”‘’—–…"


def normalize_text(text: str) -> str:
    return " ".join(unicodedata.normalize("NFKC", text).split())


def clean_word(text: str) -> str:
    return unicodedata.normalize("NFKC", text).strip().strip(WORD_EDGE_PUNCTUATION).strip()


def text_tokens(text: str) -> list[str]:
    return TOKEN_RE.findall(normalize_text(text))


def text_hash(text: str) -> str:
    return hashlib.sha1(text.encode("utf-8")).hexdigest()


def cache_key(text: str, voice: str) -> str:
    payload = json.dumps({"text": text, "voice": voice, "provider": "cosyvoice"}, sort_keys=True)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def load_dashscope_key() -> str:
    env = (os.environ.get("DASHSCOPE_API_KEY") or "").strip().strip('"').strip("'")
    if env:
        return env
    env_path = API_ROOT / ".env"
    if env_path.is_file():
        for line in env_path.read_text(encoding="utf-8").splitlines():
            if line.startswith("DASHSCOPE_API_KEY="):
                value = line.split("=", 1)[1].strip().strip('"').strip("'")
                if value:
                    return value
    # Ops convenience: pull from ECS .env without writing secrets into the repo.
    host = (os.environ.get("READING_TTS_SSH") or "acquireenglish").strip()
    try:
        result = subprocess.run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                "-o",
                "ConnectTimeout=20",
                host,
                "grep -E '^DASHSCOPE_API_KEY=' /opt/acquireenglish/services/api/.env | cut -d= -f2-",
            ],
            capture_output=True,
            text=True,
            timeout=40,
            check=False,
        )
        value = (result.stdout or "").strip().strip('"').strip("'")
        if value:
            return value
    except Exception:  # noqa: BLE001
        pass
    raise RuntimeError("DASHSCOPE_API_KEY missing (set env or services/api/.env)")


def mp3_duration_seconds(path: Path) -> float:
    ffprobe = shutil.which("ffprobe")
    if ffprobe:
        result = subprocess.run(
            [
                ffprobe,
                "-v",
                "error",
                "-show_entries",
                "format=duration",
                "-of",
                "default=noprint_wrappers=1:nokey=1",
                str(path),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        try:
            value = float((result.stdout or "").strip())
            if value > 0:
                return value
        except ValueError:
            pass
    # Rough fallback for 24 kHz CosyVoice MP3.
    return max(0.4, path.stat().st_size / 4000.0)


def approx_word_timings(text: str, duration: float) -> list[dict]:
    tokens = text_tokens(text)
    if not tokens:
        return []
    weights = [max(1, len(tok)) for tok in tokens]
    total = float(sum(weights))
    cursor = 0.0
    out: list[dict] = []
    for tok, weight in zip(tokens, weights):
        span = max(0.05, duration * (weight / total))
        # Keep last token from overshooting.
        if cursor + span > duration and tok is tokens[-1]:
            span = max(0.05, duration - cursor)
        out.append({"text": tok, "start": round(cursor, 3), "duration": round(span, 3)})
        cursor += span
    return out


def atomic_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


async def synthesize_one(tts, text: str, voice: str, out_path: Path, retries: int) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    last: Exception | None = None
    for attempt in range(retries):
        try:
            await tts.synthesize(text, str(out_path), voice=voice, language="en")
            if out_path.is_file() and out_path.stat().st_size > 64:
                return
            raise RuntimeError("empty CosyVoice audio")
        except Exception as exc:  # noqa: BLE001
            last = exc
            if out_path.exists():
                out_path.unlink(missing_ok=True)
            if attempt + 1 < retries:
                await asyncio.sleep(0.4 * (2**attempt))
    raise RuntimeError(str(last or "CosyVoice failed"))


async def build_audio(
    book: dict,
    book_path: Path,
    root: Path,
    *,
    voice_en: str,
    voice_zh: str,
    concurrency: int,
    retries: int,
) -> dict:
    sys.path.insert(0, str(API_ROOT))
    from app.services.reading_aliyun import BILINGUAL_VOICES, QwenAudioTts  # type: ignore

    for voice in (voice_en, voice_zh):
        if voice not in BILINGUAL_VOICES:
            raise ValueError(f"unsupported CosyVoice id: {voice}")

    key = load_dashscope_key()
    tts = QwenAudioTts(key)
    cache_path = root / "audio" / "manifest.json"
    try:
        old = json.loads(cache_path.read_text(encoding="utf-8")) if cache_path.is_file() else {}
    except json.JSONDecodeError:
        old = {}
    old_files = old.get("files") if isinstance(old.get("files"), dict) else {}

    jobs: list[dict] = []
    seen: set[str] = set()

    def add_job(kind: str, text: str, voice: str, rel: str, page_index: int | None = None) -> dict:
        spoken = normalize_text(text)
        key_id = cache_key(spoken, voice)
        identity = f"{kind}:{key_id}"
        if identity in seen:
            for existing in jobs:
                if existing["identity"] == identity:
                    return existing
        job = {
            "identity": identity,
            "cacheKey": key_id,
            "kind": kind,
            "text": spoken,
            "voice": voice,
            "path": rel,
            "textHash": text_hash(spoken),
            "pageIndex": page_index,
        }
        seen.add(identity)
        jobs.append(job)
        return job

    page_english: dict[int, dict] = {}
    for page in book["pages"]:
        index = int(page["index"])
        for word in page.get("words") or []:
            spoken = clean_word(str(word.get("text") or ""))
            if not spoken:
                continue
            canonical = spoken.casefold()
            rel = f"audio/words/en/{cache_key(canonical, voice_en)[:24]}.mp3"
            job = add_job("word", canonical, voice_en, rel)
            word["audio"] = job["path"]
        en_text = normalize_text(str(page.get("enText") or ""))
        if en_text:
            rel = f"audio/pages/en-{index:03d}.mp3"
            page_english[index] = add_job("english-page", en_text, voice_en, rel, index)
            page["englishAudio"] = rel
        else:
            page["englishAudio"] = None
            page_english[index] = {}
        zh_text = normalize_text(str(page.get("zhText") or ""))
        if zh_text and zh_text != "（待译）":
            rel = f"audio/pages/zh-{index:03d}.mp3"
            add_job("chinese-page", zh_text, voice_zh, rel, index)
            page["chineseAudio"] = rel
        elif zh_text:
            # Placeholder Chinese: still synthesize so validate/audio paths exist.
            rel = f"audio/pages/zh-{index:03d}.mp3"
            add_job("chinese-page", "本页译文待补。", voice_zh, rel, index)
            page["chineseAudio"] = rel
        else:
            page["chineseAudio"] = None

    sem = asyncio.Semaphore(max(1, concurrency))
    results: dict[str, dict] = {}
    errors: list[dict] = []

    async def run_job(job: dict) -> None:
        out = root / job["path"]
        cached = old_files.get(job["path"])
        if (
            isinstance(cached, dict)
            and cached.get("cacheKey") == job["cacheKey"]
            and out.is_file()
            and out.stat().st_size > 64
        ):
            results[job["path"]] = cached
            return
        async with sem:
            try:
                await synthesize_one(tts, job["text"], job["voice"], out, retries)
                entry = {
                    "cacheKey": job["cacheKey"],
                    "textHash": job["textHash"],
                    "kind": job["kind"],
                    "voice": job["voice"],
                    "bytes": out.stat().st_size,
                    "wordTimings": [],
                }
                if job["kind"] == "english-page":
                    entry["wordTimings"] = approx_word_timings(
                        job["text"], mp3_duration_seconds(out)
                    )
                results[job["path"]] = entry
            except Exception as exc:  # noqa: BLE001
                errors.append(
                    {
                        "code": "tts_failed",
                        "task": job["kind"],
                        "path": job["path"],
                        "message": str(exc)[:300],
                    }
                )

    await asyncio.gather(*(run_job(job) for job in jobs))

    for page in book["pages"]:
        index = int(page["index"])
        eng = page_english.get(index) or {}
        if eng:
            page["wordTimings"] = (results.get(eng["path"]) or {}).get("wordTimings") or []
        else:
            page["wordTimings"] = []

    book["voices"] = {"en": voice_en, "zh": voice_zh}
    atomic_json(book_path, book)
    manifest = {
        "schemaVersion": 1,
        "provider": "cosyvoice-dashscope",
        "voices": {"en": voice_en, "zh": voice_zh},
        "settings": {},
        "files": results,
        "errors": errors,
        "builtAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    atomic_json(cache_path, manifest)
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("book_json", type=Path)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--voice-en", default=DEFAULT_VOICE)
    parser.add_argument("--voice-zh", default=DEFAULT_VOICE)
    parser.add_argument("--concurrency", type=int, default=1)
    parser.add_argument("--retries", type=int, default=4)
    args = parser.parse_args()
    root = args.root.expanduser().resolve()
    book_path = args.book_json.expanduser().resolve()
    book = json.loads(book_path.read_text(encoding="utf-8"))
    try:
        manifest = asyncio.run(
            build_audio(
                book,
                book_path,
                root,
                voice_en=args.voice_en,
                voice_zh=args.voice_zh,
                concurrency=args.concurrency,
                retries=args.retries,
            )
        )
    except Exception as exc:  # noqa: BLE001
        print(json.dumps({"ok": False, "error": str(exc)[:500]}, ensure_ascii=False), file=sys.stderr)
        return 2
    summary = {
        "ok": not manifest["errors"],
        "audioFiles": len(manifest["files"]),
        "errors": len(manifest["errors"]),
        "provider": "cosyvoice-dashscope",
        "voice": args.voice_en,
    }
    print(json.dumps(summary, ensure_ascii=False))
    if manifest["errors"]:
        print(json.dumps({"errors": manifest["errors"]}, ensure_ascii=False), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
