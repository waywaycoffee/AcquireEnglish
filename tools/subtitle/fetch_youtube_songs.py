#!/usr/bin/env python3
"""从 YouTube 频道/播放列表批量抓儿歌单曲（视频 + 英文字幕 + 封面），产出 manifest 供服务端入库。

只做「取素材」，不做等级判定：等级/去重/机翻/OSS 上传都在服务端 ingest_local_media.py 做。

用法：
  python3 fetch_youtube_songs.py --url "https://www.youtube.com/@SuperSimpleSongs/videos" \
      --out /tmp/yt_songs --limit 24 --min-dur 60 --max-dur 420

依赖：yt-dlp（建议装在独立 venv 里）、有网络访问 YouTube；不需要 ffmpeg（只取 fmt 18 单文件 mp4）。
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

SKIP_WORDS = (
    "top 20", "compilation", "megamix", "playlist", "collection", "medley",
    "back to back", "full album", "1 hour", "one hour", "all songs", "mix",
    "livestream", "live stream",
)


def yt_dlp(args: list[str]) -> str:
    exe = Path(sys.executable).parent / "yt-dlp"
    cmd = [str(exe) if exe.is_file() else "yt-dlp", *args]
    out = subprocess.run(cmd, capture_output=True, text=True)
    if out.returncode != 0:
        raise RuntimeError(f"yt-dlp failed: {out.stderr[-800:]}")
    return out.stdout


def list_entries(url: str, scan: int) -> list[dict]:
    raw = yt_dlp(["-J", "--flat-playlist", "--playlist-end", str(scan), url])
    data = json.loads(raw)
    return data.get("entries") or []


def pick(entries: list[dict], *, limit: int, lo: float, hi: float) -> list[dict]:
    chosen: list[dict] = []
    for e in entries:
        title = str(e.get("title") or "")
        dur = float(e.get("duration") or 0)
        if not (lo <= dur <= hi):
            continue
        low = title.lower()
        if any(w in low for w in SKIP_WORDS):
            continue
        chosen.append({"id": e.get("id"), "title": title, "duration": dur})
        if len(chosen) >= limit:
            break
    return chosen


TS_RE = re.compile(r"(\d{2}):(\d{2}):(\d{2})\.(\d{3})")


def vtt_to_srt(vtt: str) -> str:
    """YouTube 自动字幕是 vtt 且同一句会滚动重复，这里转成干净 srt。"""
    cues: list[tuple[str, str]] = []
    blocks = re.split(r"\n\s*\n", vtt.replace("\r", ""))
    for block in blocks:
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if not lines or "-->" not in block:
            continue
        head = next((ln for ln in lines if "-->" in ln), "")
        m = TS_RE.findall(head)
        if len(m) < 2:
            continue
        body = [ln for ln in lines if "-->" not in ln and not ln.strip().isdigit()]
        text = " ".join(body)
        text = re.sub(r"<[^>]+>", "", text)
        text = re.sub(r"\s{2,}", " ", text).strip()
        if not text:
            continue
        start = ":".join(m[0][:3]) + "," + m[0][3]
        end = ":".join(m[1][:3]) + "," + m[1][3]
        if cues and cues[-1][1] == text:
            # 滚动字幕：同一句重复出现时延长上一条
            cues[-1] = (cues[-1][0], text)
            cues[-1] = (cues[-1][0].split(" --> ")[0] + " --> " + end, text)
            continue
        cues.append((f"{start} --> {end}", text))
    if not cues:
        return ""
    out = [f"{i}\n{span}\n{text}" for i, (span, text) in enumerate(cues, start=1)]
    return "\n\n".join(out) + "\n"


def download(item: dict, out_dir: Path) -> dict | None:
    """分别取 360p 视频轨与音频轨（YouTube 已无渐进式格式），合并交给服务端 ffmpeg。"""
    vid = item["id"]
    extra = os.environ.get("YT_EXTRA_ARGS", "")
    extra_args = extra.split() if extra else []
    yt_dlp(
        [
            *extra_args,
            "-f", "bv*[ext=mp4][height<=480]/bv*[height<=480]/b[ext=mp4]/b",
            "--write-auto-subs", "--sub-langs", "en.*", "--sub-format", "vtt",
            "--write-thumbnail", "--write-info-json",
            "--no-playlist", "--quiet", "--no-warnings",
            "-o", str(out_dir / f"{vid}.video.%(ext)s"),
            f"https://www.youtube.com/watch?v={vid}",
        ]
    )
    yt_dlp(
        [
            *extra_args,
            "-f", "ba[ext=m4a]/ba",
            "--no-playlist", "--quiet", "--no-warnings",
            "-o", str(out_dir / f"{vid}.audio.%(ext)s"),
            f"https://www.youtube.com/watch?v={vid}",
        ]
    )
    video = next((x for x in sorted(out_dir.glob(f"{vid}.video.*")) if x.suffix.lower() in (".mp4", ".webm", ".mkv")), None)
    audio = next((x for x in sorted(out_dir.glob(f"{vid}.audio.*")) if x.suffix.lower() in (".m4a", ".webm", ".opus", ".mp4")), None)
    vtts = sorted(out_dir.glob(f"{vid}*.vtt"))
    if video is None or audio is None or not vtts:
        return None
    srt_text = vtt_to_srt(vtts[0].read_text(encoding="utf-8", errors="ignore"))
    if len(srt_text) < 60:
        return None
    srt_path = out_dir / f"{vid}.en.srt"
    srt_path.write_text(srt_text, encoding="utf-8")
    cover = next(iter(sorted(out_dir.glob(f"{vid}*.jpg"))), None) or next(iter(sorted(out_dir.glob(f"{vid}*.webp"))), None)
    return {
        "id": vid,
        "title": item["title"],
        "duration": item["duration"],
        "video": str(video),
        "audio": str(audio),
        "en_srt": str(srt_path),
        "cover": str(cover) if cover else None,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", action="append", required=True, help="频道或播放列表 URL，可多次")
    ap.add_argument("--out", default="/tmp/yt_songs")
    ap.add_argument("--limit", type=int, default=24)
    ap.add_argument("--scan", type=int, default=400, help="每个 URL 扫描多少条")
    ap.add_argument("--min-dur", type=float, default=60)
    ap.add_argument("--max-dur", type=float, default=420)
    args = ap.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    entries: list[dict] = []
    for url in args.url:
        entries.extend(list_entries(url, args.scan))
    chosen = pick(entries, limit=args.limit, lo=args.min_dur, hi=args.max_dur)
    print(f"候选 {len(chosen)} 条（扫 {len(entries)} 条）", flush=True)

    manifest: list[dict] = []
    for item in chosen:
        try:
            got = download(item, out_dir)
        except Exception as exc:  # noqa: BLE001
            print(f"  ! {item['id']} 下载失败：{exc}", flush=True)
            continue
        if got is None:
            print(f"  - {item['id']} 缺视频/字幕，跳过", flush=True)
            continue
        manifest.append(got)
        print(f"  + {item['id']} {item['title'][:50]}", flush=True)

    (out_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"完成 {len(manifest)} 条 → {out_dir/'manifest.json'}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
