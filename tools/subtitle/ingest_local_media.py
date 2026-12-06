#!/usr/bin/env python3
"""把本地已下载的视频（含英文字幕、封面）入库成 OSS 自托管片源。

与 B 站脚本共用同一套判定：等级实测 + A0 结构口径 + 曲目 canonical 去重 + DeepSeek 机翻中字 + OSS 上传。
B 站走外链播放，这条走自托管：视频文件本身要上传 OSS，播放走 /api/content/media/oss-redirect。

用法（在 ECS 的 services/api 目录下）：
  .venv/bin/python /opt/acquireenglish/tools/subtitle/ingest_local_media.py \
      --manifest /tmp/yt_songs/manifest.json --max-items 30

manifest 每项：{"id","title","duration","video","en_srt","cover"}
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ingest_bilibili_beginner as ib  # noqa: E402
from app.services.oss_storage import oss_configured, put_file  # noqa: E402

ib._load_env(ib.API / ".env")


def already_have(rows: list[dict]) -> set[str]:
    return {ib.canonical_song(str(r.get("title") or "")) for r in rows}


def ingest_one(item: dict, rows: list[dict], *, no_translate: bool, target_level: str | None) -> dict:
    vid = str(item["id"])
    title = ib.clean_title(str(item.get("title") or vid))
    en_srt = Path(str(item["en_srt"]))
    video = Path(str(item["video"]))
    if not en_srt.is_file() or not video.is_file():
        return {"id": vid, "status": "reject", "reason": "missing_file", "title": title}

    english = en_srt.read_text(encoding="utf-8", errors="ignore")
    words = ib.load_words()
    m = ib.measure(english, words)
    if not m.get("ok"):
        return {"id": vid, "status": "reject", "reason": m.get("reason") or "measure_failed", "title": title}

    dur = float(item.get("duration") or m.get("duration_sec") or 0)
    measured = m["level"]
    if target_level == "A0":
        if not ib.a0_ok(m, dur):
            return {"id": vid, "status": "skip_level", "reason": "a0_rule_failed", "measured": measured,
                    "coverage": m["coverage"], "wpc": m["avg_words_per_cue"], "title": title}
        level = "A0"
    else:
        level = target_level or measured

    chinese = "" if no_translate else ib.translate_srt(english)

    # 视频轨与音频轨分开下载，这里合并成可播放 mp4
    merged = ib.WORK / f"{vid}.mp4"
    merged.parent.mkdir(parents=True, exist_ok=True)
    audio = Path(str(item.get("audio") or ""))
    if audio.is_file():
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", str(video), "-i", str(audio),
             "-c", "copy", "-movflags", "+faststart", str(merged)],
            check=True,
        )
    else:
        merged = video

    rel_video = f"videos/youtube_songs/{vid}.mp4"
    rel_en = f"subtitles/youtube_songs/{vid}/en.srt"
    rel_zh = f"subtitles/youtube_songs/{vid}/zh.srt" if chinese else None
    rel_cover = f"covers/youtube_songs/{vid}.jpg" if item.get("cover") else None

    local_en = ib.MEDIA / rel_en
    local_en.parent.mkdir(parents=True, exist_ok=True)
    local_en.write_text(english, encoding="utf-8")
    if chinese:
        (ib.MEDIA / rel_zh).write_text(chinese, encoding="utf-8")

    if not oss_configured():
        return {"id": vid, "status": "reject", "reason": "oss_not_configured", "title": title}

    put_file(rel_video, merged, content_type="video/mp4")
    for rel, ctype in ((rel_en, "text/plain; charset=utf-8"), (rel_zh, "text/plain; charset=utf-8")):
        if rel:
            put_file(rel, ib.MEDIA / rel, content_type=ctype)
    if rel_cover:
        cover_src = Path(str(item["cover"]))
        local_cover = ib.MEDIA / rel_cover
        local_cover.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", str(cover_src), "-frames:v", "1", str(local_cover)],
            check=True,
        )
        put_file(rel_cover, local_cover, content_type="image/jpeg")

    row = {
        "id": f"loose-oss-songs-{vid}",
        "title": title,
        "author": "Super Simple Songs",
        "skill_tag": "oral_scene",
        "topic_tags": ["daily_life"],
        "series_id": None,
        "episode": None,
        "package_id": None,
        "level": level,
        "ages": ["junior", "senior", "college", "adult"],
        "content_language": "en",
        "subtitle_langs": ["en", "zh"] if chinese else ["en"],
        "en_status": "ready",
        "zh_status": "ready" if chinese else "pending",
        "license_status": "cleared",
        "video_rel": rel_video,
        "subtitle_en_rel": rel_en,
        "subtitle_zh_rel": rel_zh,
        "cover_url": None,
        "cover_rel": rel_cover,
        "youtube_id": vid,
        "duration_sec": dur or None,
        "size_bytes": merged.stat().st_size,
        "source": "ingest_local_media",
        "source_type": "oss",
        "external_id": None,
        "playback_kind": "oss",
        "watch_url": f"https://www.youtube.com/watch?v={vid}",
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": "interest_daily_life",
        "derived_channels": ["interest", "recommend"],
        "notes": "自托管素材（YouTube 官方儿歌频道，英文字幕来自官方/自动字幕），机翻中字；一处一片",
        "difficulty": {
            "source": "official_caption_top3000_coverage",
            "coverage": m["coverage"],
            "avg_words_per_cue": m["avg_words_per_cue"],
            "words_per_min": m.get("words_per_min"),
            "type_count": m.get("type_count"),
            "measured_level": measured,
            "target_level": level,
            "measured_at": datetime.now(timezone.utc).isoformat(),
        },
    }
    rows.append(row)
    ib.save_catalog(rows)
    return {"id": vid, "status": "stored", "title": title, "level": level,
            "measured": measured, "coverage": m["coverage"], "zh": bool(chinese)}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--max-items", type=int, default=40)
    ap.add_argument("--target", default="A0", help="目标档：A0 走结构口径，其它按实测落档；auto=按实测")
    ap.add_argument("--no-translate", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    rows = ib.catalog_rows()
    have = already_have(rows)
    print(f"catalog {len(rows)} 条 / 已有曲目 {len(have)} 个", flush=True)

    target = None if args.target in ("", "auto") else args.target
    stored = 0
    for item in manifest[: args.max_items]:
        ckey = ib.canonical_song(str(item.get("title") or ""))
        if ckey in have:
            print(f"  - {item.get('id')} 同曲已存在（{ckey}）", flush=True)
            continue
        if args.dry_run:
            print(f"  ~ {item.get('id')} 待入库 {item.get('title')}", flush=True)
            continue
        try:
            res = ingest_one(item, rows, no_translate=args.no_translate, target_level=target)
        except Exception as exc:  # noqa: BLE001
            print(f"  ! {item.get('id')} 失败：{type(exc).__name__}: {exc}", flush=True)
            continue
        print(f"  {res.get('status'):10s} {item.get('id')} {res.get('reason') or ''} {res.get('title','')[:44]}", flush=True)
        if res.get("status") == "stored":
            have.add(ckey)
            stored += 1

    print(f"本轮入库 {stored} 条 / 处理 {min(len(manifest), args.max_items)} 条", flush=True)
    print(json.dumps(ib.level_counts(ib.catalog_rows()), ensure_ascii=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
