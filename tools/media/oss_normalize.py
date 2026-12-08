#!/usr/bin/env python3
"""上传前统一归一化：把视频压到手机上能硬解、能边下边播的 H.264。

规则与 `normalize_oss_videos.py` 一致：H.264 / ≤540p / ≤900kbps / faststart。
已经是合规片源时原样返回（不重复编码，避免再压一次掉画质）。

用法（脚本内）：
    from tools.media.oss_normalize import normalize_for_upload
    prepared = normalize_for_upload(local_mp4)      # 返回 Path，可能是临时文件
    put_file(rel, prepared, content_type="video/mp4")
    cleanup_normalized(prepared)

命令行：
    python3 tools/media/oss_normalize.py in.mp4 --out out.mp4
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

MAX_HEIGHT = int(os.environ.get("OSS_NORMALIZE_MAX_HEIGHT", "540"))
MAX_KBPS = int(os.environ.get("OSS_NORMALIZE_MAX_KBPS", "900"))
VIDEO_CRF = os.environ.get("OSS_NORMALIZE_CRF", "24")
VIDEO_MAXRATE = os.environ.get("OSS_NORMALIZE_MAXRATE", "800k")
AUDIO_KBPS = os.environ.get("OSS_NORMALIZE_AUDIO_KBPS", "96k")
VIDEO_SUFFIXES = (".mp4", ".mov", ".m4v", ".webm", ".mkv")


def probe(path: Path) -> dict[str, Any]:
    raw = subprocess.run(
        [
            "ffprobe", "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=codec_name,width,height,bit_rate",
            "-show_entries", "format=duration,bit_rate",
            "-of", "json", str(path),
        ],
        capture_output=True, text=True, timeout=120,
    ).stdout
    data = json.loads(raw or "{}")
    stream = (data.get("streams") or [{}])[0]
    fmt = data.get("format") or {}
    try:
        kbps = int(stream.get("bit_rate") or fmt.get("bit_rate") or 0) // 1000
    except ValueError:
        kbps = 0
    return {
        "codec": stream.get("codec_name"),
        "width": int(stream.get("width") or 0),
        "height": int(stream.get("height") or 0),
        "kbps": kbps,
    }


def is_faststart(path: Path) -> bool:
    with path.open("rb") as fh:
        head = fh.read(2 * 1024 * 1024)
    moov, mdat = head.find(b"moov"), head.find(b"mdat")
    if moov < 0:
        return False
    return mdat < 0 or moov < mdat


def needs_normalize(path: Path) -> tuple[bool, list[str]]:
    info = probe(path)
    reasons: list[str] = []
    if str(info.get("codec") or "").lower() != "h264":
        reasons.append(f"codec={info.get('codec')}")
    if info["height"] > MAX_HEIGHT:
        reasons.append(f"height={info['height']}")
    if info["kbps"] > MAX_KBPS:
        reasons.append(f"kbps={info['kbps']}")
    if not is_faststart(path):
        reasons.append("moov_at_tail")
    return bool(reasons), reasons


def normalize_video(src: Path, dst: Path) -> Path:
    subprocess.run(
        [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
            "-i", str(src),
            "-vf", f"scale=-2:'min({MAX_HEIGHT},ih)'",
            "-c:v", "libx264", "-preset", "veryfast",
            "-crf", VIDEO_CRF,
            "-maxrate", VIDEO_MAXRATE, "-bufsize", "1600k",
            "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", AUDIO_KBPS, "-ac", "2",
            "-movflags", "+faststart",
            str(dst),
        ],
        check=True,
        timeout=3600,
    )
    return dst


def normalize_for_upload(src: Path | str, *, out_dir: Path | None = None) -> Path:
    """合规则返回原路径，否则返回压好的临时 H.264 文件。"""
    src = Path(src)
    if src.suffix.lower() not in VIDEO_SUFFIXES or not src.exists():
        return src
    need, reasons = needs_normalize(src)
    if not need:
        return src
    tmpdir = Path(out_dir or tempfile.mkdtemp(prefix="ossnorm_"))
    tmpdir.mkdir(parents=True, exist_ok=True)
    dst = tmpdir / (src.stem + ".h264.mp4")
    normalize_video(src, dst)
    if os.environ.get("OSS_NORMALIZE_VERBOSE"):
        print(f"[normalize] {src.name} {reasons} -> {dst.name}", flush=True)
    return dst


def cleanup_normalized(path: Path, original: Path | str) -> None:
    """删除 normalize_for_upload 产生的临时文件（原文件保留）。"""
    try:
        if Path(path) != Path(original) and Path(path).exists():
            Path(path).unlink()
    except OSError:
        pass


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("--out", default="")
    args = ap.parse_args()
    src = Path(args.src)
    need, reasons = needs_normalize(src)
    if not need:
        print(json.dumps({"action": "skip", "reasons": [], "src": str(src)}))
        if args.out:
            Path(args.out).write_bytes(src.read_bytes())
        return 0
    dst = Path(args.out) if args.out else src.with_suffix(".h264.mp4")
    normalize_video(src, dst)
    print(json.dumps({"action": "normalized", "reasons": reasons, "src": str(src), "out": str(dst)}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
