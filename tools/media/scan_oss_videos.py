#!/usr/bin/env python3
"""扫描 OSS 片源的可播放性/流畅度指标（编码、分辨率、码率、faststart）。

用法：
  python3 scan_oss_videos.py --limit 40 --workers 4
输出 JSON 到 --out（默认 oss_video_scan.json）。
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import urllib.parse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

BASE = "https://acquireenglish.curlhairai.com"
CATALOG = Path(__file__).resolve().parents[2] / "services/api/data/video_classified_catalog.json"


def signed_url(rel: str, timeout: int = 25) -> str | None:
    url = f"{BASE}/api/content/media/oss-redirect?rel={urllib.parse.quote(rel, safe='')}"
    try:
        out = subprocess.run(
            ["curl", "-s", "-m", str(timeout), "-o", "/dev/null", "-w", "%{redirect_url}",
             "-r", "0-0", url],
            capture_output=True, text=True, timeout=timeout + 5,
        ).stdout.strip()
    except subprocess.TimeoutExpired:
        return None
    return out or None


def probe(url: str) -> dict:
    cmd = [
        "ffprobe", "-v", "error", "-rw_timeout", "15000000",
        "-select_streams", "v:0",
        "-show_entries", "stream=codec_name,width,height,bit_rate,avg_frame_rate",
        "-show_entries", "format=duration,bit_rate",
        "-of", "json", url,
    ]
    try:
        raw = subprocess.run(cmd, capture_output=True, text=True, timeout=40).stdout
        data = json.loads(raw or "{}")
    except Exception as exc:  # noqa: BLE001
        return {"error": str(exc)[:120]}
    stream = (data.get("streams") or [{}])[0]
    fmt = data.get("format") or {}
    try:
        duration = float(fmt.get("duration") or 0)
    except ValueError:
        duration = 0.0
    try:
        kbps = int(stream.get("bit_rate") or fmt.get("bit_rate") or 0) / 1000
    except ValueError:
        kbps = 0.0
    return {
        "codec": stream.get("codec_name"),
        "width": stream.get("width"),
        "height": stream.get("height"),
        "fps": stream.get("avg_frame_rate"),
        "kbps": round(kbps),
        "duration": round(duration, 1),
    }


def faststart(url: str) -> bool | None:
    """moov 出现在前 64KB 即判为 faststart（可渐进播放）。"""
    try:
        head = subprocess.run(
            ["curl", "-s", "-m", "25", "-r", "0-65535", url],
            capture_output=True, timeout=30,
        ).stdout
    except subprocess.TimeoutExpired:
        return None
    if not head:
        return None
    return head.find(b"moov") > 0 and (head.find(b"moov") < head.find(b"mdat") or head.find(b"mdat") < 0)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0, help="0 = 全部")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--out", default="oss_video_scan.json")
    args = ap.parse_args()

    data = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = [
        r for r in data.get("items", [])
        if r.get("source_type") == "oss" and r.get("video_rel") and not r.get("demo_only")
    ]
    if args.limit:
        rows = rows[: args.limit]

    def work(row: dict) -> dict:
        rel = row["video_rel"]
        url = signed_url(rel)
        if not url:
            return {"id": row["id"], "rel": rel, "error": "no signed url"}
        info = probe(url)
        info.update({"id": row["id"], "rel": rel, "size": row.get("size_bytes")})
        if not info.get("error"):
            info["faststart"] = faststart(url)
        return info

    with ThreadPoolExecutor(args.workers) as pool:
        results = list(pool.map(work, rows))

    Path(args.out).write_text(json.dumps(results, ensure_ascii=False, indent=1), encoding="utf-8")
    ok = [r for r in results if not r.get("error")]
    bad = [r for r in results if r.get("error")]
    codecs: dict[str, int] = {}
    for r in ok:
        codecs[str(r.get("codec"))] = codecs.get(str(r.get("codec")), 0) + 1
    print(json.dumps({
        "scanned": len(results),
        "ok": len(ok),
        "errors": len(bad),
        "codecs": codecs,
        "not_faststart": sum(1 for r in ok if r.get("faststart") is False),
        "over_900kbps": sum(1 for r in ok if (r.get("kbps") or 0) > 900),
        "over_720p": sum(1 for r in ok if (r.get("height") or 0) > 720),
    }, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
