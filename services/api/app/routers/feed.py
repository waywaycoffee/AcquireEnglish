"""Daily Bilibili recommendations based on user learning interests.

Recommendations are NOT cloud catalog courses — they stay separate from the
user's learning library and are meant to be imported on demand.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import time
from datetime import date

from fastapi import APIRouter, Depends, Query, Request, Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.bilibili_audio_language import ENGLISH_TAG, UNVERIFIED_TAG, sample_audio_languages
from app.bilibili_search import (
    LEVEL_HINTS,
    duration_iplus1_score,
    keywords_for_preferences,
    list_bilibili_creator_videos,
    search_bilibili_videos,
)
from app.config import settings
from app.database import get_db
from app.deps import get_current_user, get_current_user_optional
from app.followed_creators import parse_followed_creators
from app.models import User, UserLinkCourse, UserPreference
from app.schemas import (
    DailyFeedItemOut,
    YoutubeBrowseContributeIn,
    YoutubeBrowseMetaOut,
)
from app.services.english_browse_daily import (
    ENGLISH_BROWSE_KEYWORDS,
    ENGLISH_BROWSE_MAX,
    ENGLISH_BROWSE_WAIT_SEC,
    get_shared_daily_browse,
)
from app.services.authorized_channel_videos import merge_authorized_into_feed
from app.services.classified_video_catalog import merge_loose_catalog_into_feed
from app.services.youtube_browse_daily import (
    contribute_daily_youtube_browse,
    get_shared_daily_youtube_browse,
    level_queries as youtube_level_queries,
)

router = APIRouter(prefix="/feed", tags=["feed"])

# Each selected interest may contribute up to this many videos.
PER_TAG_LIMIT = 10
# Cap how many interest tags we query so the fan-out stays bounded.
MAX_INTEREST_TAGS = 5
# Recent uploads per followed Bilibili creator.
PER_CREATOR_LIMIT = 8
MAX_FOLLOWED_CREATORS = 6
# Hard ceiling: reco50 + interest 散片(~140) + live B 站 hits.
MAX_TOTAL_ITEMS = 220
# Authorized (Bob/Volka) rows are a taste of the shelf, not the whole shelf.
ENGLISH_BROWSE_AUTHORIZED_HEAD = 8
# Channel rows + series hooks 合计上限：36 格货架里 authorized 只占 12 格，
# 其余留给 200 条 OSS 散片，避免官方片单把散片挤没。
ENGLISH_BROWSE_AUTHORIZED_TOTAL = 12
# Soft deadline for English-audio sampling — never blocks returning the feed.
AUDIO_SAMPLE_WAIT_SEC = 4.0


def _parse_tags(raw: str | None) -> list[str]:
    import json

    try:
        tags = json.loads(raw or "[]")
    except Exception:
        return []
    if not isinstance(tags, list):
        return []
    return [str(t).lower() for t in tags if str(t).strip()]


# 客户端「英语水平」页保存的是中文档位标签（零基础/学龄前），分层必须落成 CEFR，
# 否则 classified_video_catalog._level_rank 认不出，目标级全被归到「其他」桶。
_LEVEL_ALIASES = {
    "零基础": "A0",
    "学龄前": "A0",
    "入门": "A1",
    "初级": "A2",
    "中级": "B1",
    "中高级": "B2",
    "高级": "C1",
    "精通": "C2",
}
_CEFR_LEVELS = {"A0", "A1", "A2", "B1", "B2", "C1", "C2"}


def normalize_level(raw: str | None, default: str = "A2") -> str:
    """把用户偏好/查询参数里的 level 归一到 CEFR（A0–C2）。"""
    text = str(raw or "").strip()
    if not text:
        return default
    upper = text.upper()
    if upper in _CEFR_LEVELS:
        return upper
    return _LEVEL_ALIASES.get(text, default)


def _stable_rank(bvid: str, day: str, user_id: int) -> str:
    return hashlib.sha256(f"{day}:{user_id}:{bvid}".encode("utf-8")).hexdigest()


def _hit_to_item(hit, *, reason: str) -> DailyFeedItemOut:
    tags = [hit.matched_tag] if hit.matched_tag else []
    return DailyFeedItemOut(
        id=f"bili-{hit.bvid}",
        bvid=hit.bvid,
        title=hit.title,
        author=hit.author,
        authorId=hit.author_mid,
        coverUrl=hit.cover_url,
        durationSec=hit.duration_sec,
        watchUrl=hit.watch_url,
        description=hit.description,
        tags=tags,
        source="bilibili",
        reason=reason,
    )


def _select_per_tag(
    candidates: list[DailyFeedItemOut],
    *,
    per_tag: int,
    max_total: int,
) -> list[DailyFeedItemOut]:
    """Keep up to [per_tag] items for each interest tag, preserving order."""
    counts: dict[str, int] = {}
    selected: list[DailyFeedItemOut] = []
    for item in candidates:
        interest = next(
            (t for t in item.tags if t not in {ENGLISH_TAG, UNVERIFIED_TAG, "followed"}),
            item.tags[0] if item.tags else "interest",
        )
        used = counts.get(interest, 0)
        if used >= per_tag:
            continue
        counts[interest] = used + 1
        selected.append(item)
        if len(selected) >= max_total:
            break
    return selected


@router.get("/daily", response_model=list[DailyFeedItemOut])
async def daily_feed(
    day: str | None = Query(default=None, alias="date"),
    level: str | None = Query(
        default=None,
        description="Optional CEFR override from the adaptive learner level (i+1).",
    ),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[DailyFeedItemOut]:
    feed_day = day or date.today().isoformat()
    pref_result = await db.execute(select(UserPreference).where(UserPreference.user_id == user.id))
    pref = pref_result.scalar_one_or_none()
    level = normalize_level(level or (pref.level if pref else None), default="A2")
    tags = _parse_tags(pref.tags_json if pref else '["slow","daily"]')
    cookie = (pref.bilibili_cookie if pref else None) or None
    followed = parse_followed_creators(
        getattr(pref, "followed_creators_json", None) if pref else None
    )

    imported_result = await db.execute(
        select(UserLinkCourse.external_id).where(
            UserLinkCourse.user_id == user.id,
            UserLinkCourse.source == "bilibili",
        )
    )
    already_imported = {str(ext) for ext in imported_result.scalars().all() if ext}

    pairs = keywords_for_preferences(level, tags)[:MAX_INTEREST_TAGS]
    # Fetch a few extras per tag so day-stable ranking / dedupe still has headroom.
    per_tag_fetch = max(PER_TAG_LIMIT, min(16, PER_TAG_LIMIT + 4))
    seen: set[str] = set()
    interest_candidates: list[DailyFeedItemOut] = []

    interest_batches = await asyncio.gather(
        *(
            asyncio.wait_for(
                search_bilibili_videos(
                    keyword, matched_tag=tag, cookie=cookie, limit=per_tag_fetch
                ),
                timeout=6,
            )
            for tag, keyword in pairs
        ),
        return_exceptions=True,
    )
    for hits in interest_batches:
        if isinstance(hits, BaseException):
            continue
        for hit in hits:
            if hit.bvid in seen or hit.bvid in already_imported:
                continue
            seen.add(hit.bvid)
            interest_candidates.append(_hit_to_item(hit, reason="interest"))

    # Prefer i+1 duration fit, then stable day rank (not pure interest noise).
    interest_candidates.sort(
        key=lambda item: (
            -duration_iplus1_score(item.durationSec, level),
            _stable_rank(item.bvid, feed_day, user.id),
        )
    )
    interest_selected = _select_per_tag(
        interest_candidates,
        per_tag=PER_TAG_LIMIT,
        max_total=min(MAX_TOTAL_ITEMS, MAX_INTEREST_TAGS * PER_TAG_LIMIT),
    )

    # Followed Bilibili creators → recent uploads (YouTube follows stored, listing deferred).
    creator_items: list[DailyFeedItemOut] = []
    bili_follows = [
        c for c in followed if c.source == "bilibili" and str(c.creator_id).isdigit()
    ][:MAX_FOLLOWED_CREATORS]
    if bili_follows:
        creator_batches = await asyncio.gather(
            *(
                asyncio.wait_for(
                    list_bilibili_creator_videos(
                        c.creator_id,
                        cookie=cookie,
                        limit=PER_CREATOR_LIMIT,
                        matched_tag="followed",
                    ),
                    timeout=6,
                )
                for c in bili_follows
            ),
            return_exceptions=True,
        )
        for creator, hits in zip(bili_follows, creator_batches):
            if isinstance(hits, BaseException):
                continue
            taken = 0
            for hit in hits:
                if hit.bvid in seen or hit.bvid in already_imported:
                    continue
                seen.add(hit.bvid)
                item = _hit_to_item(hit, reason="followed")
                if not item.author:
                    item.author = creator.display_name
                if not item.authorId:
                    item.authorId = creator.creator_id
                creator_items.append(item)
                taken += 1
                if taken >= PER_CREATOR_LIMIT:
                    break

    creator_items.sort(key=lambda item: _stable_rank(item.bvid, feed_day, user.id))
    remaining = max(0, MAX_TOTAL_ITEMS - len(interest_selected))
    merged = interest_selected + creator_items[:remaining]

    # Soft English-audio sampling: prefer verified, but never empty the feed on timeout.
    languages = await sample_audio_languages(
        [item.bvid for item in merged],
        cookie=cookie,
        wait_seconds=AUDIO_SAMPLE_WAIT_SEC,
    )
    english: list[DailyFeedItemOut] = []
    pending: list[DailyFeedItemOut] = []
    other: list[DailyFeedItemOut] = []
    for item in merged:
        lang = languages.get(item.bvid)
        if lang == "english":
            item.tags = list(item.tags) + [ENGLISH_TAG]
            english.append(item)
        elif lang == "other":
            other.append(item)
        else:
            item.tags = list(item.tags) + [UNVERIFIED_TAG]
            pending.append(item)

    # Drop confidently non-English when we have alternatives; keep pending so Discover
    # still has items when sampling is slow.
    preferred = english + pending
    if not preferred:
        preferred = other
    # Authorized Bob/Volka first, then catalog 散片 (interest/recommend), then live hits.
    merged_auth = merge_authorized_into_feed(preferred, limit=None)
    return merge_loose_catalog_into_feed(
        merged_auth, limit=MAX_TOTAL_ITEMS, level=level
    )


@router.get("/english-browse", response_model=list[DailyFeedItemOut])
async def english_browse_feed(
    q: str | None = Query(
        default=None,
        max_length=80,
        description="Optional keyword search; bypasses the shared daily list",
    ),
    level: str | None = Query(
        default=None,
        max_length=16,
        description="Optional CEFR / level hint (A1–C2); overrides profile level",
    ),
    force: bool = Query(
        default=False,
        description="Admin/debug: rebuild today's shared list (ignored when q is set)",
    ),
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> list[DailyFeedItemOut]:
    """English-audio-first Bilibili browse for the video module 「全英可逛」.

    Default feed (no ``q``) is a **shared daily list** per CEFR level: built once
    per calendar day on the server and returned identically to every user.
    Keyword search still runs live.
    """
    resolved_level = normalize_level(level, default="A2")
    cookie: str | None = None
    if user is not None:
        pref_result = await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
        pref = pref_result.scalar_one_or_none()
        if not (level or "").strip():
            resolved_level = normalize_level(pref.level if pref else None, default="A2")
        cookie = (pref.bilibili_cookie if pref else None) or None

    extra = (q or "").strip()
    if not extra:
        # Shared daily cache — same list for all users (no per-user shuffle /
        # import filtering). Cookie only used when rebuilding on cache miss.
        browse = await get_shared_daily_browse(
            resolved_level,
            cookie=cookie,
            force_rebuild=force,
        )
        # No pre-truncation here: slicing before the loose catalog merge let
        # 36 authorized YouTube rows fill the whole window, so level shelves
        # showed no A0/A1 clips at all and every item failed on CN networks.
        return merge_loose_catalog_into_feed(
            merge_authorized_into_feed(browse),
            limit=ENGLISH_BROWSE_MAX,
            level=resolved_level,
            max_authorized=ENGLISH_BROWSE_AUTHORIZED_HEAD,
            max_authorized_total=ENGLISH_BROWSE_AUTHORIZED_TOTAL,
        )

    # Live keyword search (not the shared daily shelf).
    already_imported: set[str] = set()
    if user is not None:
        imported_result = await db.execute(
            select(UserLinkCourse.external_id).where(
                UserLinkCourse.user_id == user.id,
                UserLinkCourse.source == "bilibili",
            )
        )
        already_imported = {
            str(ext) for ext in imported_result.scalars().all() if ext
        }

    level_hint = LEVEL_HINTS.get(
        (resolved_level or "A2").upper(), "英语学习"
    )
    pairs: list[tuple[str, str]] = [
        ("query", f"{extra} english native"),
        *list(ENGLISH_BROWSE_KEYWORDS),
    ][:8]

    seen: set[str] = set()
    candidates: list[DailyFeedItemOut] = []
    batches = await asyncio.gather(
        *(
            asyncio.wait_for(
                search_bilibili_videos(
                    f"{keyword} {level_hint}".strip(),
                    matched_tag=tag,
                    cookie=cookie,
                    limit=10,
                ),
                timeout=7,
            )
            for tag, keyword in pairs
        ),
        return_exceptions=True,
    )
    for hits in batches:
        if isinstance(hits, BaseException):
            continue
        for hit in hits:
            if hit.bvid in seen or hit.bvid in already_imported:
                continue
            seen.add(hit.bvid)
            candidates.append(_hit_to_item(hit, reason="english_browse"))

    day_key = date.today().isoformat()
    candidates.sort(key=lambda item: _stable_rank(item.bvid, day_key, 0))
    probe = candidates[: min(len(candidates), ENGLISH_BROWSE_MAX + 12)]

    languages = await sample_audio_languages(
        [item.bvid for item in probe],
        cookie=cookie,
        wait_seconds=ENGLISH_BROWSE_WAIT_SEC,
    )
    english: list[DailyFeedItemOut] = []
    pending: list[DailyFeedItemOut] = []
    for item in probe:
        lang = languages.get(item.bvid)
        if lang == "english":
            item.tags = list(item.tags) + [ENGLISH_TAG]
            english.append(item)
        elif lang == "other":
            continue
        else:
            item.tags = list(item.tags) + [UNVERIFIED_TAG]
            pending.append(item)

    preferred = english + pending
    return preferred[:ENGLISH_BROWSE_MAX]


@router.get("/bilibili-search", response_model=list[DailyFeedItemOut])
async def bilibili_keyword_search(
    q: str = Query(..., min_length=1, max_length=80),
    limit: int = Query(12, ge=1, le=20),
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> list[DailyFeedItemOut]:
    """Direct Bilibili video search for the library search bar.

    Unlike ``/english-browse``, this uses the query as typed (no forced
    English-native keyword remix) so learners can find any B站 video.
    """
    keyword = q.strip()
    if not keyword:
        return []
    cookie: str | None = None
    already_imported: set[str] = set()
    if user is not None:
        pref_result = await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
        pref = pref_result.scalar_one_or_none()
        cookie = (pref.bilibili_cookie if pref else None) or None
        imported_result = await db.execute(
            select(UserLinkCourse.external_id).where(
                UserLinkCourse.user_id == user.id,
                UserLinkCourse.source == "bilibili",
            )
        )
        already_imported = {
            str(ext) for ext in imported_result.scalars().all() if ext
        }
    if not cookie:
        cookie = (settings.bilibili_cookie or "").strip() or None

    try:
        hits = await asyncio.wait_for(
            search_bilibili_videos(
                keyword,
                matched_tag="search",
                cookie=cookie,
                limit=limit,
            ),
            timeout=10,
        )
    except Exception:
        return []

    out: list[DailyFeedItemOut] = []
    seen: set[str] = set()
    for hit in hits:
        if hit.bvid in seen or hit.bvid in already_imported:
            continue
        seen.add(hit.bvid)
        out.append(_hit_to_item(hit, reason="search"))
        if len(out) >= limit:
            break
    return out


@router.get("/youtube-browse", response_model=list[DailyFeedItemOut])
async def youtube_browse_feed(
    level: str | None = Query(
        default=None,
        max_length=16,
        description="CEFR level (A1–C2); defaults to profile level",
    ),
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> list[DailyFeedItemOut]:
    """Shared daily English-education YouTube shelf (no news/politics / Chinese creators).

    Built from a curated catalog on the server (ECS cannot reach YouTube). Clients
    with a VPN may enrich today's list via ``POST /feed/youtube-browse/contribute``.
    """
    resolved_level = normalize_level(level, default="A2")
    if user is not None and not (level or "").strip():
        pref_result = await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
        pref = pref_result.scalar_one_or_none()
        resolved_level = normalize_level(pref.level if pref else None, default="A2")
    browse = get_shared_daily_youtube_browse(resolved_level)
    return merge_authorized_into_feed(browse)


@router.get("/youtube-browse/meta", response_model=YoutubeBrowseMetaOut)
async def youtube_browse_meta(
    level: str = Query(default="A2", max_length=16),
) -> YoutubeBrowseMetaOut:
    """Search query seeds for VPN-side YouTube discovery on the phone."""
    level_u = (level or "A2").strip().upper() or "A2"
    return YoutubeBrowseMetaOut(
        level=level_u,
        queries=youtube_level_queries(level_u),
        day=date.today().isoformat(),
    )


@router.post("/youtube-browse/contribute", response_model=list[DailyFeedItemOut])
async def youtube_browse_contribute(
    body: YoutubeBrowseContributeIn,
    user: User = Depends(get_current_user),
) -> list[DailyFeedItemOut]:
    """Merge filtered VPN search hits into today's shared shelf for all users."""
    _ = user  # auth required to limit spam
    payload = [item.model_dump() for item in body.items]
    return contribute_daily_youtube_browse(
        body.level,
        payload,
        replace=bool(body.replace),
    )

# ---------------------------------------------------------------- catalog manifest
# 竞品（小鹦看看）的"打开就全出来"来自把条目固定的目录提前落盘、每日只拉增量。
# 这里提供一个带版本号的目录清单：客户端整包落盘成索引，版本没变就直接用本地，
# 版本变了才更新 —— 列表渲染不再依赖实时拼装。
_MANIFEST_TTL_SECONDS = 600.0
_MANIFEST_CACHE: dict[str, tuple[float, dict]] = {}


def _manifest_item(item: DailyFeedItemOut) -> dict:
    return {
        "id": item.id,
        "bvid": item.bvid,
        "title": item.title,
        "author": item.author,
        "coverUrl": item.coverUrl,
        "durationSec": item.durationSec,
        "watchUrl": item.watchUrl,
        "description": item.description,
        "tags": list(item.tags),
        "source": item.source,
        "reason": item.reason,
        "subtitleEnUrl": item.subtitleEnUrl,
        "subtitleZhUrl": item.subtitleZhUrl,
    }


async def _build_video_manifest(level: str) -> dict:
    browse = await get_shared_daily_browse(level, cookie=None)
    merged = merge_loose_catalog_into_feed(
        merge_authorized_into_feed(browse),
        limit=ENGLISH_BROWSE_MAX,
        level=level,
        max_authorized=ENGLISH_BROWSE_AUTHORIZED_HEAD,
        max_authorized_total=ENGLISH_BROWSE_AUTHORIZED_TOTAL,
    )
    items = [_manifest_item(item) for item in merged]
    fingerprint = json.dumps(
        [[i["id"], i["coverUrl"], i["title"]] for i in items],
        ensure_ascii=False,
        separators=(",", ":"),
    )
    return {
        "level": level,
        "version": hashlib.sha1(fingerprint.encode()).hexdigest()[:16],
        "generatedAt": int(time.time()),
        "count": len(items),
        "items": items,
    }


@router.get("/video-manifest")
async def video_manifest(
    request: Request,
    level: str | None = Query(default=None, max_length=16),
) -> Response:
    """Versioned catalog index for the video home (client caches it on disk)."""
    resolved = normalize_level(level, default="A2")
    cached = _MANIFEST_CACHE.get(resolved)
    now = time.monotonic()
    if cached is not None and now - cached[0] < _MANIFEST_TTL_SECONDS:
        payload = cached[1]
    else:
        payload = await _build_video_manifest(resolved)
        _MANIFEST_CACHE[resolved] = (now, payload)

    etag = f'W/"{payload["version"]}"'
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers={"ETag": etag})
    return Response(
        content=json.dumps(payload, ensure_ascii=False),
        media_type="application/json",
        headers={
            "ETag": etag,
            "Cache-Control": "public, max-age=120",
        },
    )
