#!/usr/bin/env python3
"""Build services/api/data/authorized_channel_videos.json from a reco whitelist.

Only reco50 (or similar) should feed the 视频推荐栏. Corpus-only IDs stay out
of this catalog but may still appear in word-clip seeds.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_DEFAULT_OUT = _REPO / "services" / "api" / "data" / "authorized_channel_videos.json"
_DEFAULT_WL = Path(__file__).resolve().parent / "whitelists" / "reco50.json"

_AUTHOR = {
    "bob": "Learn English with Bob the Canadian",
    "volka": "Volka English",
}
_LEVEL = {"bob": "A2", "volka": "A1"}
_BASE_TAGS = {
    "bob": [
        "bob",
        "authorized",
        "oral english",
        "conversation practice",
        "shadowing",
        "daily english",
        "learn english",
        "vlog english",
        "speak english",
    ],
    "volka": [
        "volka",
        "authorized",
        "slow english",
        "listening",
        "shadowing",
        "comprehensible input",
        "beginner english",
        "daily english",
    ],
}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--whitelist", type=Path, default=_DEFAULT_WL)
    ap.add_argument("--output", type=Path, default=_DEFAULT_OUT)
    args = ap.parse_args(argv)

    rows = json.loads(args.whitelist.read_text(encoding="utf-8"))
    if not isinstance(rows, list):
        raise SystemExit("whitelist must be a JSON list")

    items = []
    for row in rows:
        ch = str(row.get("channel") or "").strip().lower()
        vid = str(row.get("id") or "").strip()
        title = str(row.get("title") or "").strip()
        if ch not in ("bob", "volka") or not vid or not title:
            continue
        tags = list(_BASE_TAGS[ch])
        topic = str(row.get("topic") or "").strip()
        if topic and topic not in tags:
            tags.append(topic)
        items.append(
            {
                "id": f"authorized-{ch}-{vid}",
                "channel": ch,
                "youtube_id": vid,
                "title": title,
                "author": _AUTHOR[ch],
                "level": _LEVEL[ch],
                "license_status": "cleared",
                "video_rel": f"misc/word_clips/samples/{ch}/{vid}.mp4",
                "subtitle_en_rel": f"misc/word_clips/samples/{ch}/{vid}.en.srt",
                "cover_url": f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg",
                "youtube_watch_url": row.get("url") or f"https://www.youtube.com/watch?v={vid}",
                "tags": tags,
                "description": (
                    f"Authorized {_AUTHOR[ch]} · EN CC · OSS hosted · curated reco"
                ),
                "duration_sec": int(float(row.get("duration") or 0)) or None,
            }
        )

    payload = {
        "version": 2,
        "note": (
            f"Bob/Volka written-authorization reco set ({len(items)}). "
            "Media on OSS misc/word_clips/samples/{bob|volka}/; never ship in APK. "
            "Play via /api/content/media/oss-redirect. Corpus may be larger; "
            "this catalog feeds 视频推荐栏 only."
        ),
        "items": items,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {args.output} items={len(items)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
