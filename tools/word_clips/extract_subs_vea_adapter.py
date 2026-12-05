#!/usr/bin/env python3
"""Thin adapter for Video Expert Analyzer **subtitle extraction only**.

Upstream: https://github.com/ALBEDO-TABAI/video-expert-analyzer (README claims MIT;
GitHub ``license`` field is currently unset — verify before redistributing).

Scope LOCK (AcquireEnglish):
  ✅ 只用增强字幕提取（B站 API / 内嵌轨 / 可选 OCR / 可选 FunASR）
  ❌ 不做镜头评分、美感打分、scene_scores、best_shots、pipeline_enhanced AI 视觉分析
  This adapter never calls ``pipeline_enhanced.py``, ``ai_analyzer.py``, or
  any scoring / frame-ranking path.

AcquireEnglish policy for word_clips / Bob·Volka:
  1. Prefer downloadable platform EN .srt (yt-dlp) — see ``ingest_youtube_en_srt.py``.
  2. Then embedded subtitle streams via FFmpeg (this script, default).
  3. Optional handoff to a local VEA checkout for Bilibili API / OCR / FunASR.
  4. FunASR & RapidOCR are **opt-in** only (``--allow-ocr`` / ``--allow-funasr``).
     FunASR here is Paraformer-zh — poor fit for English Bob/Volka audio.
  5. English ASR when needed stays WhisperX on the 5060 Ti
     (``extract_en_srt_smart.py --engine whisperx``), not FunASR.
  6. No media into APK; API keys stay on ECS; this tool is local/dev only.

Optional VEA checkout (not vendored in git — heavy torch/FunASR):
  git clone --depth 1 https://github.com/ALBEDO-TABAI/video-expert-analyzer.git \\
    tools/vendor/video-expert-analyzer
  # or: export VIDEO_EXPERT_ANALYZER_ROOT=/path/to/video-expert-analyzer

Examples:
  # Embedded stream only (safe default; no VEA clone needed)
  python tools/word_clips/extract_subs_vea_adapter.py \\
    --video /path/to/clip.mp4 --out /path/to/clip.en.srt

  # Prefer EN-ish stream index when several exist
  python tools/word_clips/extract_subs_vea_adapter.py \\
    --video clip.mp4 --out clip.en.srt --lang-prefer en

  # Handoff to VEA subtitle scripts only (B站 API → embedded → OCR → FunASR)
  python tools/word_clips/extract_subs_vea_adapter.py \\
    --video clip.mp4 --out clip.srt --url 'https://www.bilibili.com/video/BVxxx' \\
    --via-vea --allow-ocr --allow-funasr
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_DEFAULT_VEA = _REPO / "tools" / "vendor" / "video-expert-analyzer"


def _vea_root() -> Path | None:
    env = (os.environ.get("VIDEO_EXPERT_ANALYZER_ROOT") or "").strip()
    candidates = [Path(env)] if env else []
    candidates.append(_DEFAULT_VEA)
    for p in candidates:
        if p.is_dir() and (p / "scripts" / "extract_subtitle_funasr.py").is_file():
            return p
    return None


def _list_subtitle_streams(video: Path) -> list[dict]:
    """List subtitle streams.

    Prefer real ``ffprobe -show_streams`` JSON. Some developer machines ship a
    duration-only ``ffprobe`` bash shim — fall back to parsing ``ffmpeg -i``.
    """
    cmd = [
        "ffprobe",
        "-v",
        "quiet",
        "-print_format",
        "json",
        "-show_streams",
        "-select_streams",
        "s",
        str(video),
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    out = (proc.stdout or "").strip()
    if proc.returncode == 0 and out.startswith("{"):
        try:
            data = json.loads(out)
            streams = list(data.get("streams") or [])
            if streams:
                return streams
        except json.JSONDecodeError:
            pass

    # Fallback: parse ffmpeg -i banner (works with shimmed ffprobe).
    probe = subprocess.run(
        ["ffmpeg", "-hide_banner", "-i", str(video)],
        capture_output=True,
        text=True,
        timeout=60,
    )
    banner = (probe.stderr or "") + (probe.stdout or "")
    streams: list[dict] = []
    # e.g. Stream #0:2(eng): Subtitle: subrip
    pat = re.compile(
        r"Stream #0:(\d+)(?:\(([^)]*)\))?:\s*Subtitle:\s*(\S+)",
        re.IGNORECASE,
    )
    for m in pat.finditer(banner):
        streams.append(
            {
                "index": int(m.group(1)),
                "codec_type": "subtitle",
                "codec_name": m.group(3),
                "tags": {"language": m.group(2) or ""},
            }
        )
    return streams


def _pick_stream_index(streams: list[dict], lang_prefer: str) -> int:
    """Return subtitle stream index among subtitle streams (0-based for -map 0:s:N)."""
    if not streams:
        return 0
    prefer = (lang_prefer or "").strip().lower()
    if prefer:
        for i, s in enumerate(streams):
            tags = s.get("tags") or {}
            lang = str(tags.get("language") or tags.get("LANGUAGE") or "").lower()
            title = str(tags.get("title") or "").lower()
            if prefer in lang or prefer in title or lang.startswith(prefer):
                return i
            # Common EN tags
            if prefer in {"en", "eng", "english"} and lang in {"en", "eng", "en-us", "en-gb"}:
                return i
    return 0


def extract_embedded(
    video: Path,
    out_srt: Path,
    *,
    lang_prefer: str = "en",
) -> dict:
    """Extract first matching embedded subtitle stream to .srt via ffmpeg."""
    streams = _list_subtitle_streams(video)
    out_srt.parent.mkdir(parents=True, exist_ok=True)
    if out_srt.exists():
        out_srt.unlink()

    # If probe failed, still try 0:s:0..2 — some containers report oddly.
    indices = list(range(len(streams))) if streams else [0, 1, 2]
    if streams:
        preferred = _pick_stream_index(streams, lang_prefer)
        indices = [preferred] + [i for i in indices if i != preferred]

    last_err = "no embedded subtitle streams"
    for idx in indices:
        cmd = [
            "ffmpeg",
            "-y",
            "-i",
            str(video),
            "-map",
            f"0:s:{idx}",
            str(out_srt),
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
        if proc.returncode == 0 and out_srt.is_file() and out_srt.stat().st_size >= 8:
            tags = (streams[idx].get("tags") if idx < len(streams) else {}) or {}
            return {
                "ok": True,
                "mode": "embedded",
                "out": str(out_srt),
                "stream_index": idx,
                "stream_count": len(streams) or None,
                "language": tags.get("language") or tags.get("LANGUAGE") or "",
                "title": tags.get("title") or "",
            }
        err_lines = (proc.stderr or proc.stdout or "ffmpeg failed").strip().splitlines()
        last_err = err_lines[-1] if err_lines else "ffmpeg extract failed"
        if out_srt.exists():
            out_srt.unlink()

    return {
        "ok": False,
        "mode": "embedded",
        "error": last_err if streams else "no embedded subtitle streams",
        "stream_count": len(streams),
    }


# Subtitle-only entrypoints allowed from a VEA checkout. Scoring modules are
# deliberately omitted — do not add pipeline_enhanced / ai_analyzer here.
_VEA_SUBTITLE_SCRIPTS = (
    "scripts/extract_subtitle_funasr.py",
    "scripts/fetch_bilibili_subtitle.py",
)


def extract_via_vea(
    video: Path,
    out_srt: Path,
    *,
    url: str = "",
    allow_ocr: bool = False,
    allow_funasr: bool = False,
) -> dict:
    """
    Call upstream **subtitle** scripts only (never scoring).

    Allowed: ``fetch_bilibili_subtitle.py``, ``extract_subtitle_funasr.py``.
    Forbidden: ``pipeline_enhanced.py``, ``ai_analyzer.py``, scene_scores / best_shots.

    Upstream ``extract_subtitle_funasr.py`` cascades B站 → embedded → OCR → FunASR
    with no flags. When OCR/FunASR are disallowed we only use VEA for Bilibili
    API path; safer path: run our embedded extract first, and only call VEA when
    ``url`` looks like Bilibili (API tier) or both OCR and FunASR are allowed.
    """
    root = _vea_root()
    if root is None:
        return {
            "ok": False,
            "mode": "vea",
            "error": (
                "VEA checkout not found. Clone to tools/vendor/video-expert-analyzer "
                "or set VIDEO_EXPERT_ANALYZER_ROOT. "
                "Scoring is out of scope — only subtitle scripts are used when present."
            ),
            "scoring_excluded": True,
        }

    # Without OCR/FunASR, VEA's script still falls through into those tiers.
    # Only safe to invoke upstream wholesale when both are allowed, OR when we
    # only need the Bilibili API helper.
    script = root / "scripts" / "extract_subtitle_funasr.py"
    bilibili = "bilibili.com" in (url or "").lower() or "b23.tv" in (url or "").lower()
    fetch_only = bilibili and not allow_ocr and not allow_funasr
    if fetch_only:
        fetch = root / "scripts" / "fetch_bilibili_subtitle.py"
        if not fetch.is_file():
            return {"ok": False, "mode": "bilibili_api", "error": "fetch_bilibili_subtitle.py missing"}
        m = re.search(r"(BV[a-zA-Z0-9]{10})", url)
        if not m:
            return {"ok": False, "mode": "bilibili_api", "error": "no BVid in --url"}
        out_srt.parent.mkdir(parents=True, exist_ok=True)
        proc = subprocess.run(
            [sys.executable, str(fetch), m.group(1), str(out_srt)],
            capture_output=True,
            text=True,
            timeout=90,
            cwd=str(root),
        )
        if proc.returncode == 0 and out_srt.is_file() and out_srt.stat().st_size > 10:
            return {"ok": True, "mode": "bilibili_api", "out": str(out_srt)}
        return {
            "ok": False,
            "mode": "bilibili_api",
            "error": (proc.stderr or proc.stdout or "bilibili fetch failed")[-400:],
        }

    if not (allow_ocr and allow_funasr):
        return {
            "ok": False,
            "mode": "vea",
            "error": (
                "Full VEA cascade needs --allow-ocr --allow-funasr "
                "(or use Bilibili --url for API-only). Prefer --embedded or WhisperX for EN."
            ),
        }

    out_srt.parent.mkdir(parents=True, exist_ok=True)
    cmd = [sys.executable, str(script), str(video), str(out_srt)]
    if url:
        cmd.append(url)
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=3600, cwd=str(root))
    if proc.returncode == 0 and out_srt.is_file() and out_srt.stat().st_size > 10:
        return {"ok": True, "mode": "vea_cascade", "out": str(out_srt), "log_tail": (proc.stdout or "")[-500:]}
    return {
        "ok": False,
        "mode": "vea_cascade",
        "error": (proc.stderr or proc.stdout or "vea failed")[-600:],
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--video", type=Path, required=True, help="Local video path")
    ap.add_argument("--out", type=Path, required=True, help="Output .srt path")
    ap.add_argument("--url", default="", help="Optional source URL (Bilibili for API tier)")
    ap.add_argument("--lang-prefer", default="en", help="Preferred embedded stream language tag")
    ap.add_argument(
        "--via-vea",
        action="store_true",
        help="Try VEA checkout (Bilibili API and/or full cascade)",
    )
    ap.add_argument(
        "--allow-ocr",
        action="store_true",
        help="Permit RapidOCR burned-in tier (via full VEA cascade)",
    )
    ap.add_argument(
        "--allow-funasr",
        action="store_true",
        help="Permit FunASR Chinese ASR tier (via full VEA cascade; not for EN Bob/Volka)",
    )
    ap.add_argument(
        "--skip-embedded",
        action="store_true",
        help="Do not try local FFmpeg embedded extract first",
    )
    args = ap.parse_args()

    video = args.video.expanduser().resolve()
    out = args.out.expanduser().resolve()
    if not video.is_file():
        print(f"error: video not found: {video}", file=sys.stderr)
        return 2
    if shutil.which("ffmpeg") is None:
        print("error: ffmpeg not on PATH", file=sys.stderr)
        return 2

    attempts: list[dict] = []

    if args.via_vea and args.url and ("bilibili.com" in args.url.lower() or "b23.tv" in args.url.lower()):
        r = extract_via_vea(
            video,
            out,
            url=args.url,
            allow_ocr=False,
            allow_funasr=False,
        )
        attempts.append(r)
        if r.get("ok"):
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0

    if not args.skip_embedded:
        r = extract_embedded(video, out, lang_prefer=args.lang_prefer)
        attempts.append(r)
        if r.get("ok"):
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0

    if args.via_vea:
        r = extract_via_vea(
            video,
            out,
            url=args.url,
            allow_ocr=args.allow_ocr,
            allow_funasr=args.allow_funasr,
        )
        attempts.append(r)
        if r.get("ok"):
            print(json.dumps(r, ensure_ascii=False, indent=2))
            return 0

    print(
        json.dumps(
            {
                "ok": False,
                "error": "all subtitle extraction tiers failed",
                "attempts": attempts,
                "hint": (
                    "For YouTube EN CC use ingest_youtube_en_srt.py; "
                    "for EN coverage ASR use extract_en_srt_smart.py --asr-fallback "
                    "on 5060 Ti (WhisperX/faster-whisper), not FunASR"
                ),
            },
            ensure_ascii=False,
            indent=2,
        ),
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
