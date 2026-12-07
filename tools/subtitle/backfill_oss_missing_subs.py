"""Backfill EN/ZH subtitles for OSS videos that have none.

Scope: items in ``services/api/data/video_classified_catalog.json`` whose
``subtitle_langs`` is empty (demo stubs below ``--min-bytes`` are skipped).

Runs on the GPU workstation (RTX 5060 Ti):
  signed OSS URL from ECS → download mp4
  → faster-whisper (CUDA) EN transcription → ``{id}.en.srt``
  → local Qwen via ollama (OpenAI-compatible) EN→ZH → ``{id}.zh.srt``
  → manifest rows so ``push_srt_to_oss.py`` can upload without re-running ASR.

Subtitles are a capability field, not an upload gate: nothing here blocks
``catalog_ready``.

Examples:
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py --dry-run
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py \
    --package see_talk --limit 2
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py --package see_talk

Outputs (under ``tools/subtitle/cache/missing_subs/``):
  <item-id>.mp4 / .en.srt / .zh.srt and ``manifest.jsonl`` (one row per item).

By default each finished EN/ZH pair is uploaded to OSS via ECS
(``oss_auto_upload``). Pass ``--no-push-oss`` to keep files local only.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path
from urllib.parse import quote

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
CACHE = REPO / "tools" / "subtitle" / "cache" / "missing_subs"
MANIFEST = CACHE / "manifest.jsonl"
DEFAULT_API = "https://acquireenglish.curlhairai.com"
DEFAULT_LLM = "http://127.0.0.1:11434/v1"
SIGN_SCRIPT = "/opt/acquireenglish/tools/subtitle/sign_oss_urls.py"


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def srt_stamp(seconds: float) -> str:
    ms = int(round(seconds * 1000))
    h, ms = divmod(ms, 3_600_000)
    m, ms = divmod(ms, 60_000)
    s, ms = divmod(ms, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def write_srt(path: Path, cues: list[dict]) -> None:
    lines: list[str] = []
    for idx, cue in enumerate(cues, 1):
        lines.append(str(idx))
        lines.append(f"{srt_stamp(cue['start'])} --> {srt_stamp(cue['end'])}")
        lines.append(cue["text"].strip())
        lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8")


def _parse_stamp(raw: str) -> float:
    h, m, rest = raw.split(":")
    s, ms = rest.split(",")
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000.0


def _cues_from_srt(path: Path) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    blocks = re.split(r"\n\s*\n", text.strip())
    cues: list[dict] = []
    for block in blocks:
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 2:
            continue
        # Optional index line.
        if "-->" not in lines[0] and len(lines) >= 3:
            lines = lines[1:]
        if "-->" not in lines[0]:
            continue
        left, right = [p.strip() for p in lines[0].split("-->")]
        body = " ".join(lines[1:]).strip()
        if not body:
            continue
        cues.append(
            {
                "start": _parse_stamp(left.replace(".", ",")),
                "end": _parse_stamp(right.replace(".", ",")),
                "text": body,
            }
        )
    return cues


def download(url: str, dest: Path, expect_bytes: int | None) -> None:
    if dest.exists() and dest.stat().st_size > 0:
        if not expect_bytes or abs(dest.stat().st_size - expect_bytes) < 1024:
            return
        dest.unlink()
    dest.parent.mkdir(parents=True, exist_ok=True)
    # Keep a stable suffix so partials are easy to spot and rename is atomic.
    tmp = dest.with_name(dest.name + ".download")
    # urllib hangs indefinitely on large OSS objects here (0 bytes written, no
    # timeout firing), so hand the transfer to curl with resume + retry.
    curl = shutil.which("curl")
    if curl:
        cmd = [
            curl,
            "-L",
            "--fail",
            "--retry",
            "5",
            "--retry-delay",
            "5",
            "--connect-timeout",
            "30",
            "--speed-time",
            "120",
            "--speed-limit",
            "1024",
            "-C",
            "-",
            "-o",
            str(tmp),
            url,
        ]
        for attempt in range(1, 4):
            proc = subprocess.run(cmd, capture_output=True, text=True)
            if proc.returncode == 0:
                break
            log(f"    下载重试 {attempt}/3：curl 退出码 {proc.returncode}")
            time.sleep(5)
        else:
            raise RuntimeError("curl 下载失败")
    else:
        req = urllib.request.Request(url, headers={"User-Agent": "acquireenglish-backfill/1.0"})
        if tmp.exists():
            tmp.unlink()
        with urllib.request.urlopen(req, timeout=180) as resp, tmp.open("wb") as fh:
            while True:
                chunk = resp.read(1 << 20)
                if not chunk:
                    break
                fh.write(chunk)
            fh.flush()
            os.fsync(fh.fileno())
    if not tmp.exists() or tmp.stat().st_size == 0:
        raise RuntimeError("下载结果为空")
    if expect_bytes and abs(tmp.stat().st_size - expect_bytes) > 1024:
        size = tmp.stat().st_size
        raise RuntimeError(f"下载大小不符：{size} != {expect_bytes}")
    os.replace(tmp, dest)


def signed_urls(rels: list[str], ssh_host: str) -> dict[str, str | None]:
    """Ask ECS for signed OSS URLs (the public redirect endpoint blocks reading/)."""
    result = subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=15",
            ssh_host,
            f"/opt/acquireenglish/services/api/.venv/bin/python {SIGN_SCRIPT}",
        ],
        input=json.dumps(rels),
        text=True,
        capture_output=True,
        timeout=300,
    )
    if result.returncode != 0:
        raise RuntimeError(f"ECS 签名失败：{result.stderr.strip()[:400]}")
    return json.loads(result.stdout.strip().splitlines()[-1])


def extract_wav(media: Path, wav: Path) -> None:
    """ffmpeg → 16k mono wav. Avoids PyAV/mp4 open() quirks on some platforms."""
    wav.parent.mkdir(parents=True, exist_ok=True)
    # Keep a .wav suffix so ffmpeg picks the muxer (.wav.part breaks format sniff).
    tmp = wav.with_name(wav.stem + ".part.wav")
    result = subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-i",
            str(media),
            "-ac",
            "1",
            "-ar",
            "16000",
            "-vn",
            "-f",
            "wav",
            str(tmp),
        ],
        capture_output=True,
        text=True,
        timeout=300,
    )
    if result.returncode != 0 or not tmp.exists() or tmp.stat().st_size == 0:
        raise RuntimeError(
            f"ffmpeg 抽音失败：{(result.stderr or result.stdout or '')[-400:]}"
        )
    tmp.replace(wav)


def transcribe(model, media: Path, language: str = "en") -> list[dict]:
    wav = media.with_suffix(".wav")
    if not wav.exists() or wav.stat().st_size == 0:
        extract_wav(media, wav)
    segments, _info = model.transcribe(
        str(wav),
        language=language,
        vad_filter=True,
        vad_parameters={"min_silence_duration_ms": 400},
        beam_size=5,
        condition_on_previous_text=False,
    )
    cues = []
    for seg in segments:
        text = (seg.text or "").strip()
        if not text:
            continue
        cues.append({"start": float(seg.start), "end": float(seg.end), "text": text})
    return cues


_HAN = re.compile(r"[\u4e00-\u9fff]")


def native_chat_endpoint(base: str) -> str:
    """Map an OpenAI-style base (…/v1) to ollama's native /api/chat URL.

    Only the native endpoint honours ``"think": false``; through
    ``/v1/chat/completions`` Qwen3 burns all its reasoning tokens first
    (~3-5 min per 8 cues instead of ~10 s).
    """
    base = base.rstrip("/")
    if base.endswith("/v1"):
        base = base[: -len("/v1")]
    return base + "/api/chat"


def translate(
    cues: list[dict],
    *,
    base: str,
    model_name: str,
    batch: int = 8,
    think: bool = False,
) -> list[dict]:
    """EN→ZH with the local Qwen shim; original timings are kept."""
    import urllib.error
    import urllib.request

    endpoint = native_chat_endpoint(base)
    out: list[dict] = []
    for start in range(0, len(cues), batch):
        chunk = cues[start : start + batch]
        numbered = "\n".join(f"{i + 1}. {c['text']}" for i, c in enumerate(chunk))
        prompt = (
            "你是字幕翻译。把下面每条英文字幕翻译成简体中文，只做翻译，禁止创作、禁止描写画面、"
            "禁止加粗或加任何标记。输出条数与顺序必须与输入一致，每行格式为“序号. 译文”：\n"
            + numbered
        )
        payload = json.dumps(
            {
                "model": model_name,
                "think": think,
                "stream": False,
                "messages": [{"role": "user", "content": prompt}],
                "options": {"temperature": 0.0},
            },
            ensure_ascii=False,
        ).encode("utf-8")
        raw = ""
        # urllib intermittently hangs against the local ollama endpoint on this
        # host (system proxy / WinINET interference). curl is reliable, so use
        # it and fall back to urllib only when curl is unavailable.
        curl = shutil.which("curl")
        tmp_payload = Path(tempfile.gettempdir()) / "ae_subtitle_translate.json"
        if curl:
            tmp_payload.write_bytes(payload)
        for attempt in range(3):
            try:
                if curl:
                    proc = subprocess.run(
                        [
                            curl,
                            "-s",
                            "-m",
                            "300",
                            "-X",
                            "POST",
                            endpoint,
                            "-H",
                            "Content-Type: application/json",
                            "-H",
                            f"Authorization: Bearer {os.environ.get('SUBTITLE_LLM_KEY', 'local')}",
                            "--data-binary",
                            "@" + str(tmp_payload),
                        ],
                        capture_output=True,
                        timeout=320,
                    )
                    body = json.loads(proc.stdout.decode("utf-8", "replace") or "{}")
                else:
                    req = urllib.request.Request(
                        endpoint,
                        data=payload,
                        headers={
                            "Content-Type": "application/json",
                            "Authorization": f"Bearer {os.environ.get('SUBTITLE_LLM_KEY', 'local')}",
                        },
                        method="POST",
                    )
                    with urllib.request.urlopen(req, timeout=300) as resp:
                        body = json.loads(resp.read().decode("utf-8"))
                raw = ((body.get("message") or {}).get("content") or "").strip()
                if not raw:
                    raw = (
                        ((body.get("choices") or [{}])[0].get("message") or {}).get(
                            "content"
                        )
                        or ""
                    ).strip()
                if raw:
                    break
            except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, subprocess.TimeoutExpired) as exc:
                log(f"    翻译重试 {attempt + 1}/3：{exc}")
                time.sleep(2 * (attempt + 1))
                raw = ""
        if not raw:
            log("    翻译失败，本批回退原文")
        mapping: dict[int, str] = {}
        for line in raw.splitlines():
            m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
            if m:
                mapping[int(m.group(1))] = m.group(2).strip()
        for idx, cue in enumerate(chunk, 1):
            zh = mapping.get(idx) or ""
            src_len = max(len(cue["text"]), 1)
            # Reject drift: empty, non-Chinese, markdown noise, or wildly longer
            # than the source line (the model likes to invent scene narration).
            if (
                not zh
                or not _HAN.search(zh)
                or "**" in zh
                or len(zh) > max(40, src_len * 4)
            ):
                zh = cue["text"]
            out.append({"start": cue["start"], "end": cue["end"], "text": zh})
    return out


def pick_items(catalog: dict, args) -> list[dict]:
    chosen = []
    for item in catalog.get("items", []):
        if item.get("subtitle_langs"):
            continue
        rel = item.get("video_rel") or ""
        if not rel.endswith(".mp4"):
            continue
        if int(item.get("size_bytes") or 0) < args.min_bytes:
            continue
        pkg = item.get("package_id") or ""
        series = item.get("series_id") or ""
        if args.package and pkg not in args.package.split(","):
            continue
        if args.rel_prefix and not rel.startswith(args.rel_prefix):
            continue
        if not pkg and not series and not args.include_misc:
            continue
        chosen.append(item)
    if args.limit:
        chosen = chosen[: args.limit]
    return chosen


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", type=Path, default=CATALOG)
    ap.add_argument("--package", default="", help="逗号分隔，如 see_talk,walk")
    ap.add_argument("--rel-prefix", default="")
    ap.add_argument("--include-misc", action="store_true", help="也处理无 series/package 的散片")
    ap.add_argument("--min-bytes", type=int, default=500_000)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--api-base", default=DEFAULT_API)
    ap.add_argument("--source", choices=["ecs", "api"], default="ecs",
                    help="ecs=向 ECS 要 OSS 签名 URL（默认，覆盖 reading/ 前缀）")
    ap.add_argument("--ssh-host", default="acquireenglish")
    ap.add_argument("--model", default="small.en")
    ap.add_argument("--device", default="cuda")
    ap.add_argument("--compute-type", default="int8_float16")
    ap.add_argument("--llm-base", default=os.environ.get("SUBTITLE_LLM_BASE", DEFAULT_LLM))
    ap.add_argument("--llm-model", default=os.environ.get("SUBTITLE_LLM_MODEL", "qwen2.5:3b"))
    ap.add_argument("--no-translate", action="store_true")
    ap.add_argument(
        "--drop-media",
        action="store_true",
        help="删除已成功条目的本地 mp4，节省磁盘（默认仍删 wav）",
    )
    ap.add_argument(
        "--push-oss",
        dest="push_oss",
        action="store_true",
        default=True,
        help="字幕写完后经 ECS 自动上传 OSS（默认开启）",
    )
    ap.add_argument(
        "--no-push-oss",
        dest="push_oss",
        action="store_false",
        help="只写本地缓存，不上传 OSS",
    )
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    catalog = json.loads(args.catalog.read_text("utf-8"))
    items = pick_items(catalog, args)
    log(f"待补字幕 {len(items)} 条（模型 {args.model} / {args.device}）")
    if not items:
        return 0
    if args.dry_run:
        for item in items[:20]:
            size = int(item.get("size_bytes") or 0) / 1e6
            log(f"  {item['id']}  {item['video_rel']}  {size:.1f}MB")
        if len(items) > 20:
            log(f"  ... 另外 {len(items) - 20} 条")
        return 0

    CACHE.mkdir(parents=True, exist_ok=True)
    urls: dict[str, str | None] = {}
    if args.source == "ecs":
        urls = signed_urls([i["video_rel"] for i in items], args.ssh_host)
        log(f"已获取 {sum(1 for v in urls.values() if v)}/{len(items)} 个签名 URL")

    from faster_whisper import WhisperModel

    t0 = time.time()
    model = WhisperModel(args.model, device=args.device, compute_type=args.compute_type)
    log(f"模型加载完成 {time.time() - t0:.1f}s")

    done = 0
    failed: list[tuple[str, str]] = []
    for idx, item in enumerate(items, 1):
        item_id = item["id"]
        rel = item["video_rel"]
        mp4 = CACHE / f"{item_id}.mp4"
        en_srt = CACHE / f"{item_id}.en.srt"
        zh_srt = CACHE / f"{item_id}.zh.srt"
        log(f"[{idx}/{len(items)}] {rel}")
        need_en = args.force or not (en_srt.exists() and en_srt.stat().st_size > 0)
        need_zh = (not args.no_translate) and (
            args.force or not (zh_srt.exists() and zh_srt.stat().st_size > 0)
        )
        if not need_en and not need_zh:
            log("    已有 EN/ZH，跳过")
            done += 1
            continue
        try:
            if need_en and (not mp4.exists() or mp4.stat().st_size == 0):
                if args.source == "api":
                    url = f"{args.api_base}/api/content/media/oss-redirect?rel={quote(rel, safe='')}"
                else:
                    url = urls.get(rel) or ""
                    if not url:
                        raise RuntimeError("ECS 未返回签名 URL")
                download(url, mp4, item.get("size_bytes"))
                log(f"    下载完成 {mp4.stat().st_size / 1e6:.1f}MB")
            cues: list[dict] = []
            duration = 0.0
            if need_en:
                started = time.time()
                cues = transcribe(model, mp4)
                if not cues:
                    raise RuntimeError("转写结果为空（可能无人声）")
                write_srt(en_srt, cues)
                duration = cues[-1]["end"]
                log(
                    f"    EN {len(cues)} 条 / {duration / 60:.1f} 分钟 / 耗时 {time.time() - started:.0f}s"
                )
            zh_ok = zh_srt.exists() and zh_srt.stat().st_size > 0 and not args.force
            if need_zh:
                if not cues:
                    # Resume path: rebuild cues from existing EN SRT timings/text.
                    cues = _cues_from_srt(en_srt)
                if not cues:
                    raise RuntimeError("无 EN 字幕可译")
                zh_cues = translate(cues, base=args.llm_base, model_name=args.llm_model)
                write_srt(zh_srt, zh_cues)
                zh_ok = True
                duration = duration or zh_cues[-1]["end"]
                log("    ZH 完成")
            stem = rel[: -len(".mp4")]
            row = {
                "id": item_id,
                "video_rel": rel,
                "en_rel": stem + ".en.srt",
                "zh_rel": stem + ".zh.srt" if zh_ok else None,
                "cues": len(cues) if cues else 0,
                "duration_sec": round(duration, 1) if duration else None,
                "en_file": str(en_srt),
                "zh_file": str(zh_srt) if zh_ok else None,
                "finished_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
            }
            with MANIFEST.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")
            if args.push_oss:
                from oss_auto_upload import upload_from_manifest_row  # noqa: WPS433

                ok_n, fail_n, errs = upload_from_manifest_row(
                    row, ssh_host=args.ssh_host
                )
                if fail_n:
                    raise RuntimeError(
                        f"OSS 上传失败 {fail_n}：{(errs or [''])[0][:200]}"
                    )
                log(f"    OSS 已上传 {ok_n} 个字幕文件")
            # Free disk/RAM on small machines: drop wav always, mp4 after success.
            for junk in (mp4.with_suffix(".wav"), mp4.with_name(mp4.stem + ".part.wav")):
                try:
                    if junk.exists():
                        junk.unlink()
                except OSError:
                    pass
            if args.drop_media:
                try:
                    if mp4.exists():
                        mp4.unlink()
                except OSError:
                    pass
            done += 1
        except Exception as exc:
            log(f"    失败：{exc}")
            failed.append((item_id, str(exc)))

    log(f"完成 {done}/{len(items)}，失败 {len(failed)}，总耗时 {(time.time() - t0) / 60:.1f} 分钟")
    for item_id, err in failed:
        log(f"  失败 {item_id}: {err}")
    return 0 if not failed else 1


if __name__ == "__main__":
    raise SystemExit(main())
