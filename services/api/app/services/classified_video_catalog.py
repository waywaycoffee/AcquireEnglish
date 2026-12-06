"""Load video_classified_catalog.json and expose interest/recommend 散片 to feed.

Loose rows: no series_id / package_id, license cleared, catalog_ready, not demo.
OSS rows play via oss-redirect with source=authorized so the App reuses the
existing authorized preview import path. Bilibili rows keep source=bilibili.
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
    return Path(__file__).resolve().parents[2] / "data" / "video_classified_catalog.json"


def _load_catalog() -> dict[str, Any]:
    global _CATALOG_CACHE
    if _CATALOG_CACHE is not None:
        return _CATALOG_CACHE
    path = catalog_path()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        _CATALOG_CACHE = raw if isinstance(raw, dict) else {}
    except Exception:
        logger.exception("classified video catalog read failed %s", path)
        _CATALOG_CACHE = {}
    return _CATALOG_CACHE


def clear_classified_catalog_cache() -> None:
    global _CATALOG_CACHE
    _CATALOG_CACHE = None


def oss_redirect_path(relative: str) -> str:
    rel = (relative or "").strip().lstrip("/")
    return f"/api/content/media/oss-redirect?rel={quote(rel, safe='')}"


def _is_loose_ready(row: dict[str, Any]) -> bool:
    if row.get("demo_only"):
        return False
    if str(row.get("license_status") or "").strip().lower() != "cleared":
        return False
    if row.get("series_id") or row.get("package_id"):
        return False
    flag = row.get("catalog_ready")
    if flag is False:
        return False
    source_type = str(row.get("source_type") or "oss").strip().lower()
    if source_type == "oss":
        return bool(str(row.get("video_rel") or "").strip())
    return bool(str(row.get("external_id") or "").strip())


def _row_to_feed(row: dict[str, Any]) -> DailyFeedItemOut | None:
    title = str(row.get("title") or "").strip()
    if not title:
        return None
    source_type = str(row.get("source_type") or "oss").strip().lower()
    topics = [
        str(t).strip()
        for t in (row.get("topic_tags") or [])
        if str(t).strip()
    ]
    tags = ["interest", "recommend", "loose", *topics]
    level = str(row.get("level") or "").strip()
    if level:
        tags.append(level)

    duration = row.get("duration_sec")
    try:
        duration_sec = float(duration) if duration is not None else None
    except (TypeError, ValueError):
        duration_sec = None

    item_id = str(row.get("id") or "").strip()
    cover = str(row.get("cover_url") or row.get("cover_rel") or "").strip() or None

    if source_type == "bilibili":
        bvid = str(row.get("external_id") or "").strip()
        if not bvid.startswith("BV"):
            return None
        watch = str(row.get("watch_url") or "").strip()
        if not watch:
            watch = f"https://www.bilibili.com/video/{bvid}"
        return DailyFeedItemOut(
            id=item_id or f"loose-bili-{bvid}",
            bvid=bvid,
            title=title,
            author=str(row.get("author") or "").strip(),
            authorId="bilibili",
            coverUrl=cover,
            durationSec=duration_sec,
            watchUrl=watch,
            description=str(row.get("notes") or "").strip() or None,
            tags=tags,
            source="bilibili",
            reason="interest_loose",
        )

    # Default: OSS mp4 via authorized-shaped feed item (App preview path).
    rel = str(row.get("video_rel") or "").strip()
    if not rel:
        return None
    watch = str(row.get("watch_url") or "").strip() or oss_redirect_path(rel)
    # bvid field is reused as a stable opaque id for authorized imports.
    opaque = item_id or rel.replace("/", "-")
    return DailyFeedItemOut(
        id=item_id or f"loose-oss-{opaque}",
        bvid=opaque,
        title=title,
        author=str(row.get("author") or "AcquireEnglish").strip(),
        authorId="catalog",
        coverUrl=cover,
        durationSec=duration_sec,
        watchUrl=watch,
        description=str(row.get("notes") or "").strip() or None,
        tags=tags,
        source="authorized",
        reason="interest_loose",
    )


_TOPIC_ORDER = (
    "travel",
    "film",
    "gaming",
    "campus",
    "workplace",
    "tech",
    "daily_life",
)


def list_loose_feed_items(*, topic: str | None = None) -> list[DailyFeedItemOut]:
    catalog = _load_catalog()
    raw_items = catalog.get("items") if isinstance(catalog.get("items"), list) else []
    want = (topic or "").strip().lower()
    by_topic: dict[str, list[DailyFeedItemOut]] = {t: [] for t in _TOPIC_ORDER}
    other: list[DailyFeedItemOut] = []
    seen: set[str] = set()
    for row in raw_items:
        if not isinstance(row, dict) or not _is_loose_ready(row):
            continue
        topics = [
            str(t).strip().lower()
            for t in (row.get("topic_tags") or [])
            if str(t).strip()
        ]
        if want and want not in topics:
            continue
        item = _row_to_feed(row)
        if item is None or item.id in seen:
            continue
        seen.add(item.id)
        primary = next((t for t in _TOPIC_ORDER if t in topics), None)
        if primary is None:
            other.append(item)
        else:
            by_topic[primary].append(item)

    for bucket in by_topic.values():
        bucket.sort(key=lambda item: item.title.lower())
    other.sort(key=lambda item: item.title.lower())

    # Round-robin so a feed limit does not wipe out late-alphabet topics.
    out: list[DailyFeedItemOut] = []
    buckets = [by_topic[t] for t in _TOPIC_ORDER if by_topic[t]]
    if other:
        buckets.append(other)
    index = 0
    while buckets:
        progressed = False
        for bucket in list(buckets):
            if index < len(bucket):
                out.append(bucket[index])
                progressed = True
            else:
                buckets.remove(bucket)
        if not progressed:
            break
        index += 1
    return out


def merge_loose_catalog_into_feed(
    items: list[DailyFeedItemOut],
    *,
    limit: int | None = None,
    after_authorized: bool = True,
) -> list[DailyFeedItemOut]:
    """Insert cleared 散片 after authorized Bob/Volka, before live B 站 hits."""
    loose = list_loose_feed_items()
    if not loose:
        return items[:limit] if limit is not None else items

    seen: set[str] = set()
    auth: list[DailyFeedItemOut] = []
    rest: list[DailyFeedItemOut] = []
    for item in items:
        key = item.id or item.bvid
        if key:
            seen.add(key)
        if item.bvid:
            seen.add(item.bvid)
        is_auth_channel = (
            item.source == "authorized" and item.reason == "authorized_channel"
        )
        if after_authorized and is_auth_channel:
            auth.append(item)
        else:
            rest.append(item)

    loose_kept: list[DailyFeedItemOut] = []
    for item in loose:
        key = item.id or item.bvid
        if key and key in seen:
            continue
        if item.bvid and item.bvid in seen:
            continue
        if key:
            seen.add(key)
        if item.bvid:
            seen.add(item.bvid)
        loose_kept.append(item)

    merged = auth + loose_kept + rest
    if limit is not None:
        return merged[: max(0, limit)]
    return merged
