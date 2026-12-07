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
from urllib.parse import quote, unquote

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


# Bilibili「看美剧学」teaching edits burn an inset drama window + side
# phonetic chrome into the frame. Learners read that as an App PiP; keep
# them out of shelves (prefer clean OSS drama clips instead).
_TEACHING_PIP_TITLE_MARKERS = (
    "看美剧学",
    "逐句讲解影子跟读",
    "老友记影子跟读",
)
_TEACHING_PIP_BVIDS = frozenset(
    {
        "BV1phynYEEBx",
        "BV1CmnnzYEpt",
    }
)


def _has_teaching_pip_chrome(row: dict[str, Any]) -> bool:
    ext = str(row.get("external_id") or "").strip()
    if ext in _TEACHING_PIP_BVIDS:
        return True
    blob = f"{row.get('title') or ''} {row.get('notes') or ''}"
    return any(marker in blob for marker in _TEACHING_PIP_TITLE_MARKERS)


def _is_loose_ready(row: dict[str, Any]) -> bool:
    if row.get("demo_only"):
        return False
    if _has_teaching_pip_chrome(row):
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
    cover_url = str(row.get("cover_url") or "").strip()
    cover_rel = str(row.get("cover_rel") or "").strip()
    if cover_url:
        cover = cover_url
    elif cover_rel:
        cover = oss_redirect_path(cover_rel)
    else:
        cover = None

    if source_type == "bilibili":
        bvid = str(row.get("external_id") or "").strip()
        if not bvid.startswith("BV"):
            return None
        watch = str(row.get("watch_url") or "").strip()
        if not watch:
            watch = f"https://www.bilibili.com/video/{bvid}"
        # Softsubs live on OSS (subtitles/bilibili/<BV>/en.srt|zh.srt). The
        # player only learns about them through these URLs — without them the
        # episode looks like a burned-in 硬字幕 course and shows the ASR CTA.
        sub_en_rel = str(row.get("subtitle_en_rel") or "").strip()
        sub_zh_rel = str(row.get("subtitle_zh_rel") or "").strip()
        return DailyFeedItemOut(
            id=item_id or f"loose-bili-{bvid}",
            bvid=bvid,
            title=title,
            author=str(row.get("author") or "").strip(),
            authorId="bilibili",
            coverUrl=cover,
            durationSec=duration_sec,
            subtitleEnUrl=oss_redirect_path(sub_en_rel) if sub_en_rel else None,
            subtitleZhUrl=oss_redirect_path(sub_zh_rel) if sub_zh_rel else None,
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
    # When the catalog marks the row as OSS-hosted, always play the object —
    # do not let a leftover YouTube/Bilibili watch_url hijack preview.
    if str(row.get("source_type") or "").strip().lower() == "oss":
        watch = oss_redirect_path(rel)
    else:
        watch = str(row.get("watch_url") or "").strip() or oss_redirect_path(rel)
    # bvid field is reused as a stable opaque id for authorized imports.
    opaque = item_id or rel.replace("/", "-")
    en_rel = str(row.get("subtitle_en_rel") or "").strip()
    zh_rel = str(row.get("subtitle_zh_rel") or "").strip()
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
        subtitleEnUrl=oss_redirect_path(en_rel) if en_rel else None,
        subtitleZhUrl=oss_redirect_path(zh_rel) if zh_rel else None,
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

# CEFR ordering used for i+1-ish rail balancing (A0 = 零基础 first).
_LEVEL_ORDER = {"A0": 0, "A1": 1, "A2": 2, "B1": 3, "B2": 4, "C1": 5, "C2": 6}


AUDIO_LANG_EN = "en"


def _has_english_transcript(row: dict[str, Any]) -> bool:
    if str(row.get("subtitle_en_rel") or "").strip():
        return True
    return "en" in {str(t).strip().lower() for t in (row.get("subtitle_langs") or [])}


def _english_only_row(row: dict[str, Any]) -> bool:
    """推荐位「纯英文」= 内容是英语 + 有英语字幕/转写。

    中文字幕轨不影响判定：中英字幕按需一起加载，不算「非英文片源」；
    真正要卡的是「内容本身是不是英语」（口播混中文的不进推荐）。
    同时推荐位要能挂上英文字幕，没有英语转写的不进推荐。
    """
    lang = str(row.get("content_language") or "").strip().lower()
    known_english = lang == AUDIO_LANG_EN if lang else _has_english_transcript(row)
    return known_english and _has_english_transcript(row)


def _row_media_key(row: dict[str, Any]) -> str:
    """片源身份：同一段媒体（不论被克隆几次）只算一个。"""
    return (
        str(row.get("video_rel") or "").strip()
        or str(row.get("external_id") or "").strip()
        or str(row.get("id") or "").strip()
    )


def _row_passes(row: dict[str, Any], *, english_only: bool) -> bool:
    return not english_only or _english_only_row(row)


def _level_rank(row_level: str, want: str) -> int:
    """0 = exact level, 1 = adjacent (±1), 2 = everything else."""
    have = _LEVEL_ORDER.get((row_level or "").strip().upper())
    target = _LEVEL_ORDER.get((want or "").strip().upper())
    if have is None or target is None:
        return 2
    gap = abs(have - target)
    return 0 if gap == 0 else (1 if gap == 1 else 2)


def _prefer_level(items: list[DailyFeedItemOut], level: str | None) -> list[DailyFeedItemOut]:
    """Stable partition: exact level first, then neighbours, then the rest."""
    want = (level or "").strip().upper()
    if not want:
        return items
    buckets: dict[int, list[DailyFeedItemOut]] = {0: [], 1: [], 2: []}
    for item in items:
        row_level = ""
        for tag in item.tags or []:
            if str(tag).upper() in _LEVEL_ORDER:
                row_level = str(tag)
                break
        buckets[_level_rank(row_level, want)].append(item)
    return buckets[0] + buckets[1] + buckets[2]


def list_loose_feed_items(
    *,
    topic: str | None = None,
    level: str | None = None,
    english_only: bool = False,
    exclude_media: set[str] | None = None,
) -> list[DailyFeedItemOut]:
    catalog = _load_catalog()
    raw_items = catalog.get("items") if isinstance(catalog.get("items"), list) else []
    want = (topic or "").strip().lower()
    by_topic: dict[str, list[DailyFeedItemOut]] = {t: [] for t in _TOPIC_ORDER}
    other: list[DailyFeedItemOut] = []
    seen: set[str] = set()
    seen_media: set[str] = set()
    skip_media = {k for k in (exclude_media or set()) if k}
    for row in raw_items:
        if not isinstance(row, dict) or not _is_loose_ready(row):
            continue
        if not _row_passes(row, english_only=english_only):
            continue
        media = _row_media_key(row)
        if media and (media in skip_media or media in seen_media):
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
        if media:
            seen_media.add(media)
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
    return _prefer_level(out, level)


def _episode_no(row: dict[str, Any]) -> int:
    raw = row.get("episode")
    if isinstance(raw, int):
        return raw
    digits = "".join(ch for ch in str(raw or "") if ch.isdigit())
    return int(digits) if digits else 10**6


def list_series_hook_items(
    *,
    level: str | None = None,
    per_series: int = 1,
    english_only: bool = False,
    exclude_media: set[str] | None = None,
) -> list[DailyFeedItemOut]:
    """First [per_series] episodes of each cleared series, as 推荐「入口集」.

    Loose-only rails end after one video; a series hook lets the rail hand the
    user into a multi-episode run (the rest stays in 追更新).
    """
    catalog = _load_catalog()
    raw_items = catalog.get("items") if isinstance(catalog.get("items"), list) else []
    by_series: dict[str, list[dict[str, Any]]] = {}
    for row in raw_items:
        if not isinstance(row, dict) or row.get("demo_only"):
            continue
        if _has_teaching_pip_chrome(row):
            continue
        if str(row.get("license_status") or "").strip().lower() != "cleared":
            continue
        if row.get("catalog_ready") is False:
            continue
        if not str(row.get("series_id") or "").strip():
            continue
        if not _row_passes(row, english_only=english_only):
            continue
        if str(row.get("source_type") or "oss").strip().lower() == "oss":
            if not str(row.get("video_rel") or "").strip():
                continue
        elif not str(row.get("external_id") or "").strip():
            continue
        by_series.setdefault(str(row["series_id"]), []).append(row)

    skip_media = {k for k in (exclude_media or set()) if k}
    out: list[DailyFeedItemOut] = []
    seen_media: set[str] = set()
    for series_id in sorted(by_series):
        rows = by_series[series_id]
        rows.sort(
            key=lambda r: (
                _episode_no(r),
                str(r.get("id") or r.get("title") or ""),
            )
        )
        for row in rows:
            if len([1 for i in out if f"series:{series_id}" in i.tags]) >= max(
                1, per_series
            ):
                break
            media = _row_media_key(row)
            if media and (media in skip_media or media in seen_media):
                continue
            item = _row_to_feed(row)
            if item is None:
                continue
            if media:
                seen_media.add(media)
            item.reason = "series_hook"
            item.tags = list(item.tags) + ["series_hook", f"series:{series_id}"]
            out.append(item)
    return _prefer_level(out, level)


def _item_media_key(item: DailyFeedItemOut) -> str:
    """Same 片源 identity for feed items (OSS rel path or bilibili BV id)."""
    if item.source == "bilibili" and item.bvid:
        return f"bili:{item.bvid}"
    url = str(item.watchUrl or "")
    if "oss-redirect" in url and "rel=" in url:
        rel = url.split("rel=", 1)[1].split("&", 1)[0]
        return unquote(rel)
    return item.id or item.bvid or url


def merge_loose_catalog_into_feed(
    items: list[DailyFeedItemOut],
    *,
    limit: int | None = None,
    after_authorized: bool = True,
    level: str | None = None,
    include_series_hooks: bool = True,
    english_only: bool = True,
) -> list[DailyFeedItemOut]:
    """Insert cleared 散片 after authorized Bob/Volka, before live B 站 hits.

    Rules enforced here (also documented in video_taxonomy.json):
      * [level] orders the pool by CEFR closeness (A0 → exact level first).
      * [english_only] keeps the rail 纯英文：内容是英语且有英文字幕；中英字幕
        可一起加载，中文字幕轨不算不合格.
      * 同一段媒体在一份 feed 里只出现一次：散片/入口集的媒体若已被上方
        authorized / 追更新条目占用，直接跳过，不重复推。
      * [include_series_hooks] appends the first episode(s) of each cleared
        series so the rail can hand the user into a multi-episode run.
    """
    seen_media: set[str] = set()
    for item in items:
        key = _item_media_key(item)
        if key:
            seen_media.add(key)

    loose = list_loose_feed_items(
        level=level, english_only=english_only, exclude_media=seen_media
    )
    hooks = (
        list_series_hook_items(
            level=level, english_only=english_only, exclude_media=seen_media
        )
        if include_series_hooks
        else []
    )
    if not loose and not hooks:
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

    def _keep(candidate: list[DailyFeedItemOut]) -> list[DailyFeedItemOut]:
        kept: list[DailyFeedItemOut] = []
        for item in candidate:
            key = item.id or item.bvid
            media = _item_media_key(item)
            if (key and key in seen) or (item.bvid and item.bvid in seen):
                continue
            if media and media in seen_media:
                continue
            if key:
                seen.add(key)
            if item.bvid:
                seen.add(item.bvid)
            if media:
                seen_media.add(media)
            kept.append(item)
        return kept

    loose_kept = _keep(loose)
    hooks_kept = _keep(hooks)

    if limit is None:
        merged = auth + loose_kept + hooks_kept + rest
    else:
        # Keep the rail from being 100% loose clips: put series hooks inside the
        # visible window so a "看完这条" has somewhere to continue.
        head = max(0, int(limit * 0.6))
        merged = auth + loose_kept[:head] + hooks_kept + loose_kept[head:] + rest
        return merged[: max(0, limit)]
    return merged
