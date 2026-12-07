"""Authorized Bob / Volka channel videos for home / video recommendation rails.

V1.3 play model: stream from YouTube (``youtube_watch_url``); OSS holds
subtitles (and optional covers) under ``misc/word_clips/samples/{bob|volka}/``.
Legacy ``video_rel`` MP4 on OSS is optional offline fallback only — never ship
media in the APK.
"""

from __future__ import annotations

import json
import logging
from pathlib import Path
from typing import Any
from urllib.parse import quote

from app.schemas import DailyFeedItemOut

logger = logging.getLogger(__name__)

_CATALOG_CACHE: dict[str, Any] | None = None


def catalog_path() -> Path:
    return Path(__file__).resolve().parents[2] / "data" / "authorized_channel_videos.json"


def _load_catalog() -> dict[str, Any]:
    global _CATALOG_CACHE
    if _CATALOG_CACHE is not None:
        return _CATALOG_CACHE
    path = catalog_path()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        _CATALOG_CACHE = raw if isinstance(raw, dict) else {}
    except Exception:
        logger.exception("authorized channel catalog read failed %s", path)
        _CATALOG_CACHE = {}
    return _CATALOG_CACHE


def oss_redirect_path(relative: str) -> str:
    rel = (relative or "").strip().lstrip("/")
    return f"/api/content/media/oss-redirect?rel={quote(rel, safe='')}"


def _item_to_feed(row: dict[str, Any]) -> DailyFeedItemOut | None:
    youtube_id = str(row.get("youtube_id") or "").strip()
    title = str(row.get("title") or "").strip()
    if not youtube_id or not title:
        return None
    if str(row.get("license_status") or "").strip().lower() != "cleared":
        return None
    channel = str(row.get("channel") or "").strip().lower() or "authorized"
    yt_watch = str(row.get("youtube_watch_url") or "").strip()
    if not yt_watch:
        yt_watch = f"https://www.youtube.com/watch?v={youtube_id}"
    video_rel = str(row.get("video_rel") or "").strip()
    # Prefer YouTube source play; OSS mp4 only if explicitly forced.
    play_mode = str(row.get("play_mode") or "youtube").strip().lower()
    if play_mode in {"oss", "oss_mp4", "offline"} and video_rel:
        watch_url = oss_redirect_path(video_rel)
    else:
        watch_url = yt_watch
    tags = [str(t) for t in (row.get("tags") or []) if str(t).strip()]
    if channel and channel not in tags:
        tags = [channel, *tags]
    if "authorized" not in tags:
        tags = ["authorized", *tags]
    duration = row.get("duration_sec")
    try:
        duration_sec = float(duration) if duration is not None else None
    except (TypeError, ValueError):
        duration_sec = None
    en_rel = str(row.get("subtitle_en_rel") or "").strip()
    zh_rel = str(row.get("subtitle_zh_rel") or "").strip()
    if not en_rel and video_rel.endswith(".mp4"):
        # Convention: beside the clip — {id}.en.srt
        en_rel = f"{video_rel[:-4]}.en.srt"
    if not zh_rel and video_rel.endswith(".mp4"):
        zh_rel = f"{video_rel[:-4]}.zh.srt"
    return DailyFeedItemOut(
        id=str(row.get("id") or f"authorized-{channel}-{youtube_id}"),
        bvid=youtube_id,
        title=title,
        author=str(row.get("author") or "").strip(),
        authorId=channel or None,
        coverUrl=str(row.get("cover_url") or "").strip() or None,
        durationSec=duration_sec,
        watchUrl=watch_url,
        description=str(row.get("description") or "").strip() or None,
        tags=tags,
        source="authorized",
        reason="authorized_channel",
        subtitleEnUrl=oss_redirect_path(en_rel) if en_rel else None,
        subtitleZhUrl=oss_redirect_path(zh_rel) if zh_rel else None,
    )


def list_authorized_feed_items(*, channel: str | None = None) -> list[DailyFeedItemOut]:
    catalog = _load_catalog()
    raw_items = catalog.get("items") if isinstance(catalog.get("items"), list) else []
    want = (channel or "").strip().lower()
    out: list[DailyFeedItemOut] = []
    seen: set[str] = set()
    for row in raw_items:
        if not isinstance(row, dict):
            continue
        if want and str(row.get("channel") or "").strip().lower() != want:
            continue
        item = _item_to_feed(row)
        if item is None or item.id in seen:
            continue
        seen.add(item.id)
        out.append(item)
    return out


def merge_authorized_into_feed(
    items: list[DailyFeedItemOut],
    *,
    limit: int | None = None,
) -> list[DailyFeedItemOut]:
    """Prepend cleared Bob/Volka picks; keep existing order for the rest."""
    authorized = list_authorized_feed_items()
    if not authorized:
        return items[:limit] if limit is not None else items
    seen = {item.id for item in authorized}
    seen.update(item.bvid for item in authorized if item.bvid)
    merged = list(authorized)
    for item in items:
        key = item.id or item.bvid
        if key and key in seen:
            continue
        if item.bvid and item.bvid in seen:
            continue
        seen.add(item.id)
        if item.bvid:
            seen.add(item.bvid)
        merged.append(item)
    if limit is not None:
        return merged[: max(0, limit)]
    return merged


def catalog_lookup(youtube_id: str) -> dict[str, Any] | None:
    vid = (youtube_id or "").strip()
    if not vid:
        return None
    for row in _load_catalog().get("items") or []:
        if isinstance(row, dict) and str(row.get("youtube_id") or "").strip() == vid:
            return row
    return None
