"""Backfill EN/ZH subtitles for OSS videos that have none.

Scope: items in ``services/api/data/video_classified_catalog.json`` whose
``subtitle_langs`` is empty (demo stubs below ``--min-bytes`` are skipped).

Runs on the GPU workstation (RTX 5060 Ti):
  download mp4 from the public media endpoint
  → faster-whisper (CUDA) EN transcription → ``{id}.en.srt``
  → local Qwen via ollama (OpenAI-compatible) EN→ZH → ``{id}.zh.srt``
  → manifest rows so ``push_srt_to_oss.py`` can upload and the catalog can be
    refreshed without re-running ASR.

Examples:
  # dry run, show what would be processed
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py --dry-run

  # first two see_talk episodes as a smoke test
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py \
    --package see_talk --limit 2

  # full see_talk batch
  tools/subtitle/.venv/Scripts/python.exe tools/subtitle/backfill_oss_missing_subs.py --package see_talk

Outputs (all under ``tools/subtitle/cache/missing_subs/``):
  <item-id>.mp4 / .en.srt / .zh.srt
  manifest.jsonl   one JSON row per finished item
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.request
from pathlib import Path
from urllib.parse import quote

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
CACHE = REPO / "tools" / "subtitle" / "cache" / "missing_subs"
MANIFEST = CACHE / "manifest.jsonl"
DEFAULT_API = "https://acquireenglish.curlhairai.com"
DEFAULT_LLM = "http://127.0.0.1:11434/v1"


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


_DLL_HANDLES: list = []


def prepare_cuda_dlls() -> None:
    """Windows: ctranslate2 needs cuBLAS/cuDNN DLLs from the nvidia-* wheels."""
    if os.name != "nt":
        return
    for path in (Path(sys.prefix) / "Lib" / "site-packages" / "nvidia").glob("*/bin"):
        os.environ["PATH"] = str(path) + os.pathsep + os.environ.get("PATH", "")
        _DLL_HANDLES.append(os.add_dll_directory(str(path)))


def blank(value) -> bool:
    return not value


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


def audio_duration(path: Path) -> float:
    from faster_whisper.audio import decode_audio  # noqa: F401  (ensures av loaded)

    try:
        import av

        with av.open(str(path)) as container:
            return float(container.duration or 0) / 1_000_000
    except Exception:
        return 0.0


def download(url: str, dest: Path, expect_bytes: int | None) -> None:
    if dest.exists() and dest.stat().st_size > 0:
        if not expect_bytes or abs(dest.stat().st_size - expect_bytes) < 1024:
            return
        dest.unlink()
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "acquireenglish-backfill/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as fh:
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            fh.write(chunk)
    tmp.replace(dest)


_SIGN_SCRIPT = "/opt/acquireenglish/tools/subtitle/sign_oss_urls.py"


def signed_urls(rels: list[str], ssh_host: str) -> dict[str, str | None]:
    """Ask ECS for signed OSS URLs (media redirect endpoint only allows a few prefixes)."""
    import subprocess

    result = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", ssh_host,
         f"/opt/acquireenglish/services/api/.venv/bin/python {_SIGN_SCRIPT}"],
        input=json.dumps(rels),
        text=True,
        capture_output=True,
        timeout=300,
    )
    if result.returncode != 0:
        raise RuntimeError(f"ECS 签名失败：{result.stderr.strip()[:400]}")
    payload = result.stdout.strip().splitlines()[-1]
    return json.loads(payload)


def transcribe(model, media: Path, language: str = "en") -> list[dict]:
    segments, info = model.transcribe(
        str(media),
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


def _native_chat_url(base: str) -> str:
    """Map an OpenAI-style base (…/v1) to ollama's native /api/chat endpoint."""
    base = base.rstrip("/")
    if base.endswith("/v1"):
        base = base[: -len("/v1")]
    return base + "/api/chat"


def translate(
    cues: list[dict], *, base: str, model_name: str, batch: int = 12, think: bool = False
) -> list[dict]:
    """EN→ZH with the local Qwen shim; keeps original timings.

    Uses ollama's native ``/api/chat`` so ``think: false`` is honoured —
    Qwen3's reasoning tokens otherwise dominate wall time (~3 min vs ~10 s
    per 12-cue batch).
    """
    url = _native_chat_url(base)
    out: list[dict] = []
    for start in range(0, len(cues), batch):
        chunk = cues[start : start + batch]
        numbered = "\n".join(f"{i + 1}. {c['text']}" for i, c in enumerate(chunk))
        prompt = (
            "把下面的英文字幕逐条翻译成简体中文，保持条数和顺序，每行以“序号. ”开头，"
            "不要合并、不要解释、不要加标点以外的内容：\n" + numbered
        )
        payload = json.dumps(
            {
                "model": model_name,
                "think": think,
                "stream": False,
                "options": {"temperature": 0.2},
                "messages": [{"role": "user", "content": prompt}],
            }
        ).encode("utf-8")
        req = urllib.request.Request(url, data=payload, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            raw = ((data.get("message") or {}).get("content") or "").strip()
        except Exception as exc:  # translation is best-effort
            log(f"    翻译失败，回退原文：{exc}")
            raw = ""
        mapping: dict[int, str] = {}
        for line in raw.splitlines():
            m = re.match(r"^\s*(\d+)[.、)]\s*(.+)$", line.strip())
            if m:
                mapping[int(m.group(1))] = m.group(2).strip()
        for idx, cue in enumerate(chunk, 1):
            zh = mapping.get(idx) or ""
            if not zh or not _HAN.search(zh):
                zh = cue["text"]
            out.append({"start": cue["start"], "end": cue["end"], "text": zh})
    return out


def pick_items(catalog: dict, args) -> list[dict]:
    items = catalog.get("items", [])
    chosen = []
    for item in items:
        if not blank(item.get("subtitle_langs")):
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
            log(f"  {item['id']}  {item['video_rel']}  {int(item.get('size_bytes') or 0) / 1e6:.1f}MB")
        if len(items) > 20:
            log(f"  ... 另外 {len(items) - 20} 条")
        return 0

    CACHE.mkdir(parents=True, exist_ok=True)
    urls: dict[str, str | None] = {}
    if args.source == "ecs":
        urls = signed_urls([i["video_rel"] for i in items], args.ssh_host)
        log(f"已获取 {sum(1 for v in urls.values() if v)}/{len(items)} 个签名 URL")
    prepare_cuda_dlls()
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
        if en_srt.exists() and en_srt.stat().st_size > 0 and not args.force:
            log("    已有 EN 字幕，跳过")
            done += 1
            continue
        try:
            if not mp4.exists() or mp4.stat().st_size == 0:
                if args.source == "api":
                    url = f"{args.api_base}/api/content/media/oss-redirect?rel={quote(rel, safe='')}"
                else:
                    url = urls.get(rel) or ""
                    if not url:
                        raise RuntimeError("ECS 未返回签名 URL")
                download(url, mp4, item.get("size_bytes"))
                log(f"    下载完成 {mp4.stat().st_size / 1e6:.1f}MB")
            started = time.time()
            cues = transcribe(model, mp4)
            if not cues:
                raise RuntimeError("转写结果为空（可能无人声）")
            write_srt(en_srt, cues)
            duration = cues[-1]["end"]
            log(f"    EN {len(cues)} 条 / {duration / 60:.1f} 分钟 / 耗时 {time.time() - started:.0f}s")
            zh_ok = False
            if not args.no_translate:
                zh_cues = translate(cues, base=args.llm_base, model_name=args.llm_model)
                write_srt(zh_srt, zh_cues)
                zh_ok = True
                log("    ZH 完成")
            en_rel = rel[: -len(".mp4")] + ".en.srt"
            zh_rel = rel[: -len(".mp4")] + ".zh.srt"
            row = {
                "id": item_id,
                "video_rel": rel,
                "en_rel": en_rel,
                "zh_rel": zh_rel if zh_ok else None,
                "cues": len(cues),
                "duration_sec": round(duration, 1),
                "en_file": str(en_srt),
                "zh_file": str(zh_srt) if zh_ok else None,
                "finished_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
            }
            with MANIFEST.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")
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
