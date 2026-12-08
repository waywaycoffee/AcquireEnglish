#!/usr/bin/env python3
"""把 OSS 上的教学视频统一转成手机上能硬解、能边下边播的 H.264。

背景：抓取自 YouTube 的片源是 **AV1**（av01），多数 Android 机型没有 AV1
硬解，mpv 只能软解 720p，结果是掉帧、发热、音画不同步——用户感知为"卡"。
另外部分文件码率偏高、moov 在尾部（需要整包下载才能起播）。

本脚本对每条 OSS 片源：
  1. ffprobe 判定是否需要归一化（非 h264 / 高度 > 540 / 码率 > 900k / 非 faststart）；
  2. 需要时用 ffmpeg 转 540p H.264 + AAC 96k + faststart；
  3. 原件先备份到 `_originals/<原 rel>`（不可逆操作的可回滚保障）；
  4. 覆盖上传，写回 catalog 的 size_bytes / playback 元信息；
  5. 进度落盘，可断点续跑。

用法：
  export OSS_AK=... OSS_SK=...
  python3 tools/media/normalize_oss_videos.py --workers 3            # 全量
  python3 tools/media/normalize_oss_videos.py --limit 5 --dry-run     # 试跑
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
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any

import oss2

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services/api/data/video_classified_catalog.json"
PROGRESS = REPO / "services/api/data/video_transcode_progress.json"

BUCKET = os.environ.get("OSS_BUCKET", "acquireenglish")
ENDPOINT = os.environ.get("OSS_ENDPOINT_URL", "https://oss-cn-guangzhou.aliyuncs.com")
REGION = os.environ.get("OSS_REGION", "cn-guangzhou")
KEY_PREFIX = os.environ.get("OSS_KEY_PREFIX", "media")

MAX_HEIGHT = 540
MAX_KBPS = 900
VIDEO_CRF = 24
VIDEO_MAXRATE = "800k"
AUDIO_KBPS = "96k"

# Some machines ship a tiny bash "ffprobe shim" that only answers duration.
# Prefer a real ffmpeg binary and fall back to parsing `ffmpeg -i` stderr.
FFMPEG = os.environ.get("FFMPEG") or shutil.which("ffmpeg") or "ffmpeg"
FFPROBE = os.environ.get("FFPROBE") or shutil.which("ffprobe") or "ffprobe"


def bucket() -> oss2.Bucket:
    ak = os.environ.get("OSS_AK") or os.environ.get("OSS_ACCESS_KEY_ID")
    sk = os.environ.get("OSS_SK") or os.environ.get("OSS_ACCESS_KEY_SECRET")
    if not ak or not sk:
        raise SystemExit("缺少 OSS_AK / OSS_SK 环境变量")
    auth = oss2.AuthV4(ak, sk)
    return oss2.Bucket(auth, ENDPOINT, BUCKET, region=REGION)


def key_for(rel: str) -> str:
    rel = rel.lstrip("/")
    return f"{KEY_PREFIX}/{rel}" if KEY_PREFIX else rel


def _probe_via_ffmpeg(path: Path) -> dict[str, Any]:
    """Parse stream metadata from ffmpeg -i when ffprobe is missing/shimmed."""
    proc = subprocess.run(
        [FFMPEG, "-hide_banner", "-i", str(path)],
        capture_output=True,
        text=True,
        timeout=120,
    )
    text = proc.stderr or ""
    codec = None
    width = height = 0
    kbps = 0
    duration = 0.0
    m = re.search(r"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)", text)
    if m:
        duration = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))
    m = re.search(
        r"Video:\s*([A-Za-z0-9_]+)(?:\s|\().*?,\s*(\d{2,5})x(\d{2,5})",
        text,
        re.DOTALL,
    )
    if m:
        codec = m.group(1).lower()
        width, height = int(m.group(2)), int(m.group(3))
    m = re.search(r"Video:.*?(\d+)\s*kb/s", text, re.DOTALL)
    if m:
        kbps = int(m.group(1))
    else:
        m = re.search(r"bitrate:\s*(\d+)\s*kb/s", text)
        if m:
            kbps = int(m.group(1))
    # Brand hint when stream line is incomplete (truncated download / odd mux).
    if not codec:
        head = path.read_bytes()[:64]
        if b"av01" in head or b"av1C" in head:
            codec = "av1"
        elif b"avc1" in head:
            codec = "h264"
    return {
        "codec": codec,
        "width": width,
        "height": height,
        "kbps": kbps,
        "duration": duration,
    }


def probe(path: Path) -> dict[str, Any]:
    raw = ""
    err = ""
    try:
        proc = subprocess.run(
            [
                FFPROBE, "-v", "error", "-select_streams", "v:0",
                "-show_entries", "stream=codec_name,width,height,bit_rate",
                "-show_entries", "format=duration,bit_rate",
                "-of", "json", str(path),
            ],
            capture_output=True, text=True, timeout=120,
        )
        raw = proc.stdout or ""
        err = proc.stderr or ""
    except (OSError, subprocess.SubprocessError):
        return _probe_via_ffmpeg(path)

    if "shim" in err.lower() or not raw.strip():
        return _probe_via_ffmpeg(path)

    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return _probe_via_ffmpeg(path)

    stream = (data.get("streams") or [{}])[0]
    fmt = data.get("format") or {}
    try:
        kbps = int(stream.get("bit_rate") or fmt.get("bit_rate") or 0) // 1000
    except ValueError:
        kbps = 0
    try:
        duration = float(fmt.get("duration") or 0)
    except ValueError:
        duration = 0.0
    info = {
        "codec": stream.get("codec_name"),
        "width": int(stream.get("width") or 0),
        "height": int(stream.get("height") or 0),
        "kbps": kbps,
        "duration": duration,
    }
    if not info.get("codec"):
        return _probe_via_ffmpeg(path)
    return info


def is_faststart(path: Path) -> bool:
    """moov 在 mdat 之前 = 可边下边播。"""
    with path.open("rb") as fh:
        head = fh.read(2 * 1024 * 1024)
    moov, mdat = head.find(b"moov"), head.find(b"mdat")
    if moov < 0:
        return False
    return mdat < 0 or moov < mdat


def needs_transcode(info: dict[str, Any], faststart: bool) -> tuple[bool, list[str]]:
    reasons: list[str] = []
    if str(info.get("codec") or "").lower() != "h264":
        reasons.append(f"codec={info.get('codec')}")
    if int(info.get("height") or 0) > MAX_HEIGHT:
        reasons.append(f"height={info.get('height')}")
    if int(info.get("kbps") or 0) > MAX_KBPS:
        reasons.append(f"kbps={info.get('kbps')}")
    if not faststart:
        reasons.append("moov_at_tail")
    return bool(reasons), reasons


def transcode(src: Path, dst: Path) -> None:
    subprocess.run(
        [
            FFMPEG, "-hide_banner", "-loglevel", "error", "-y",
            "-i", str(src),
            "-vf", f"scale=-2:'min({MAX_HEIGHT},ih)'",
            "-c:v", "libx264", "-preset", "veryfast",
            "-crf", str(VIDEO_CRF),
            "-maxrate", VIDEO_MAXRATE, "-bufsize", "1600k",
            "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", AUDIO_KBPS, "-ac", "2",
            "-movflags", "+faststart",
            str(dst),
        ],
        check=True,
        timeout=3600,
    )


def process_one(bkt: oss2.Bucket, rel: str, *, dry_run: bool, backup: bool) -> dict[str, Any]:
    key = key_for(rel)
    out: dict[str, Any] = {"rel": rel}
    with tempfile.TemporaryDirectory() as tmp:
        tmpdir = Path(tmp)
        src = tmpdir / "src.mp4"
        t0 = time.time()
        bkt.get_object_to_file(key, str(src))
        out["download_sec"] = round(time.time() - t0, 1)
        out["src_bytes"] = src.stat().st_size
        info = probe(src)
        out["src"] = info
        faststart = is_faststart(src)
        need, reasons = needs_transcode(info, faststart)
        out["reasons"] = reasons
        if not need:
            out["action"] = "skip"
            return out
        if dry_run:
            out["action"] = "would-transcode"
            return out
        dst = tmpdir / "out.mp4"
        t0 = time.time()
        transcode(src, dst)
        out["transcode_sec"] = round(time.time() - t0, 1)
        if dst.stat().st_size == 0:
            out["action"] = "error"
            out["error"] = "empty output"
            return out
        out["dst_bytes"] = dst.stat().st_size
        out["dst"] = probe(dst)
        out["dst_faststart"] = is_faststart(dst)
        if backup:
            backup_key = key_for(f"_originals/{rel}")
            if not bkt.object_exists(backup_key):
                bkt.put_object_from_file(backup_key, str(src))
        t0 = time.time()
        bkt.put_object_from_file(key, str(dst))
        out["upload_sec"] = round(time.time() - t0, 1)
        out["action"] = "transcoded"
        out["content_type"] = "video/mp4"
        return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--workers", type=int, default=2)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--no-backup", action="store_true", help="跳过原件备份（不建议）")
    ap.add_argument("--only", default="", help="只处理 rel 前缀，如 misc/")
    ap.add_argument("--skip", default="", help="跳过 rel 前缀，如 reading/")
    args = ap.parse_args()

    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = [
        r for r in catalog.get("items", [])
        if r.get("source_type") == "oss" and r.get("video_rel") and not r.get("demo_only")
    ]
    if args.only:
        rows = [r for r in rows if str(r["video_rel"]).startswith(args.only)]
    if args.skip:
        rows = [r for r in rows if not str(r["video_rel"]).startswith(args.skip)]

    # 顺序：先 bob/volka 口播课（用户最常点开的推荐位），再 see_talk 系列，
    # 之后儿歌与其余；同优先级内按文件大小升序，先让更多条目变可用。
    def _prio(rel: str) -> tuple[int, int]:
        if rel.startswith("misc/word_clips/samples/"):
            return (0, 0)
        if rel.startswith("reading/see_talk"):
            return (1, 0)
        if rel.startswith("videos/youtube_songs"):
            return (2, 0)
        if rel.startswith("course/"):
            return (3, 0)
        return (4, 0)

    rows.sort(key=lambda r: (_prio(str(r["video_rel"])), int(r.get("size_bytes") or 0)))

    done: dict[str, Any] = {}
    if PROGRESS.exists():
        try:
            done = json.loads(PROGRESS.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            done = {}
    todo = [r for r in rows if r["video_rel"] not in done or done[r["video_rel"]].get("action") == "error"]
    if args.limit:
        todo = todo[: args.limit]

    print(json.dumps({"candidates": len(rows), "todo": len(todo), "workers": args.workers}, ensure_ascii=False))
    bkt = bucket()
    started = time.time()
    with ThreadPoolExecutor(args.workers) as pool:
        futures = {
            pool.submit(
                process_one, bkt, str(r["video_rel"]), dry_run=args.dry_run, backup=not args.no_backup
            ): r
            for r in todo
        }
        for idx, fut in enumerate(as_completed(futures), 1):
            row = futures[fut]
            try:
                result = fut.result()
            except Exception as exc:  # noqa: BLE001
                result = {"rel": row["video_rel"], "action": "error", "error": str(exc)[:200]}
            result["id"] = row.get("id")
            done[str(row["video_rel"])] = result
            if result.get("action") == "transcoded":
                row["size_bytes"] = result.get("dst_bytes")
                row["video_codec"] = (result.get("dst") or {}).get("codec")
                row["video_height"] = (result.get("dst") or {}).get("height")
                row["faststart"] = True
                row["normalized_at"] = time.strftime("%Y-%m-%dT%H:%M:%S")
            print(
                f"[{idx}/{len(todo)}] {result.get('action')} {row['video_rel']} "
                f"{result.get('src_bytes', 0)//1024}K->{result.get('dst_bytes', 0)//1024}K "
                f"{result.get('reasons', [])} {result.get('error', '')}",
                flush=True,
            )
            if not args.dry_run and idx % 5 == 0:
                PROGRESS.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")

    if not args.dry_run:
        PROGRESS.write_text(json.dumps(done, ensure_ascii=False, indent=1), encoding="utf-8")
        catalog.setdefault("meta", {})["normalized_at"] = time.strftime("%Y-%m-%dT%H:%M:%S")
        CATALOG.write_text(json.dumps(catalog, ensure_ascii=False, indent=1), encoding="utf-8")
    summary = {
        "elapsed_sec": round(time.time() - started, 1),
        "transcoded": sum(1 for v in done.values() if v.get("action") == "transcoded"),
        "skipped": sum(1 for v in done.values() if v.get("action") == "skip"),
        "errors": sum(1 for v in done.values() if v.get("action") == "error"),
    }
    print(json.dumps(summary, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
