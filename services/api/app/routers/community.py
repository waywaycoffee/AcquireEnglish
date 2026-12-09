"""Interactive community: posts, leaderboards, similar users, vocab PK."""

from __future__ import annotations

import json
import re
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Literal
from urllib.parse import urlparse

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import Select, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.deps import get_current_user, get_current_user_optional
from app.followed_creators import parse_followed_creators
from app.models import (
    ChallengePostStat,
    CommunityComment,
    CommunityContentEngage,
    CommunityMaterialPack,
    CommunityPost,
    CommunityPostLike,
    CommunityProfile,
    CommunityReclassifyRequest,
    User,
    UserPreference,
    UserStudyStatsDaily,
    UserAvatarLoadout,
    VocabItem,
    VocabPkChallenge,
)
from app.routers.community_social import post_guard, blocked_ids, notice
from app.services.bilibili_reply import post_video_reply
from app.services.community_classify import classify_share_text, extract_bvid
from app.services.netdisk_share_link import netdisk_share_provider

router = APIRouter(prefix="/community", tags=["community"], dependencies=[Depends(post_guard)])

PostKind = Literal[
    "team_invite",
    "share_bilibili",
    "share_netdisk",
    "feedback",
    "learning_result",
    "method",
    "question",
    "imitation",
    "shadowing",
    "sentence_make",
]
LeaderboardMetric = Literal[
    "study_today",
    "study_week",
    "study_month",
    "study_year",
    "vocab",
    "video_count",
    "video_seconds",
    "reading_seconds",
    "vocab_seconds",
    "vocab_learned",
]
LeaderboardPeriod = Literal["day", "month", "year"]
PkStatus = Literal["pending", "completed", "declined"]

_DAY_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_LEGACY_KIND = {
    "share_link": "share_bilibili",
    "podcast_placeholder": "feedback",
}
_OUTPUT_KINDS = {
    "learning_result",
    "method",
    "question",
    "imitation",
    "shadowing",
    "sentence_make",
}
_OUTPUT_DEFAULT_TITLE = {
    "learning_result": "学习成果",
    "method": "学习方法",
    "question": "学习问答",
    "imitation": "句子仿写",
    "shadowing": "跟读投稿",
    "sentence_make": "选词造句",
}
_CAFE_LEGACY_PATHS = {f"/community/explore/cafe/{stage}" for stage in range(1, 5)}


def _normalize_kind(kind: str) -> str:
    return _LEGACY_KIND.get(kind, kind)


def _public_name(user: User) -> str:
    name = (user.display_name or "").strip()
    if name:
        return name[:40]
    return f"学员{user.id:04d}"


def _parse_tags(raw: str | None) -> list[str]:
    try:
        data = json.loads(raw or "[]")
    except Exception:
        return []
    if not isinstance(data, list):
        return []
    return [str(x) for x in data if isinstance(x, str)][:20]


async def _ensure_profile(db: AsyncSession, user: User) -> CommunityProfile:
    result = await db.execute(
        select(CommunityProfile).where(CommunityProfile.user_id == user.id)
    )
    profile = result.scalar_one_or_none()
    if profile is not None:
        return profile
    pref = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
    ).scalar_one_or_none()
    profile = CommunityProfile(
        user_id=user.id,
        english_level=pref.level if pref else "A2",
    )
    db.add(profile)
    await db.flush()
    return profile


async def _vocab_count(db: AsyncSession, user_id: int) -> int:
    return int(
        (
            await db.execute(
                select(func.count())
                .select_from(VocabItem)
                .where(VocabItem.user_id == user_id)
            )
        ).scalar()
        or 0
    )


async def _credit_score(db: AsyncSession, user_id: int) -> int:
    """Public credit shell: likes on posts + forks of owned material packs."""
    likes = int(
        (
            await db.execute(
                select(func.coalesce(func.sum(CommunityPost.like_count), 0)).where(
                    CommunityPost.user_id == user_id,
                    CommunityPost.status == "visible",
                )
            )
        ).scalar()
        or 0
    )
    forks = int(
        (
            await db.execute(
                select(func.coalesce(func.sum(CommunityMaterialPack.fork_count), 0)).where(
                    CommunityMaterialPack.owner_id == user_id,
                    CommunityMaterialPack.status == "visible",
                )
            )
        ).scalar()
        or 0
    )
    return likes + forks * 5


def _profile_out(profile: CommunityProfile, *, vocab_count: int, credit_score: int) -> CommunityProfileOut:
    return CommunityProfileOut(
        bio=profile.bio or "",
        looking_for_partner=bool(profile.looking_for_partner),
        show_on_leaderboard=bool(profile.show_on_leaderboard),
        english_level=profile.english_level,
        vocab_count=vocab_count,
        credit_score=credit_score,
    )


def _attach_output_link(raw: str | None) -> str | None:
    """Accept legacy cafe paths or http(s) learning links; reject garbage."""
    if not raw:
        return None
    text = raw.strip()
    if not text:
        return None
    if text in _CAFE_LEGACY_PATHS:
        return text
    parsed = urlparse(text)
    if parsed.scheme not in {"http", "https"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="link_url 须为 http(s) 链接或合法素材引用",
        )
    host = parsed.netloc.split("@")[-1].split(":")[0]
    if _host_is_youtube(host):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="因政策原因，暂时不支持分享 YouTube 视频，请改用 B 站链接",
        )
    return text


class CommunityProfileOut(BaseModel):
    bio: str = ""
    looking_for_partner: bool = False
    show_on_leaderboard: bool = True
    english_level: str | None = None
    vocab_count: int = 0
    credit_score: int = 0


class CommunityProfileUpdate(BaseModel):
    bio: str | None = Field(default=None, max_length=280)
    looking_for_partner: bool | None = None
    show_on_leaderboard: bool | None = None
    english_level: str | None = Field(default=None, max_length=16)


class CommunityPostOut(BaseModel):
    id: int
    kind: str
    title: str
    body: str
    link_url: str | None = None
    link_title: str | None = None
    link_cover: str | None = None
    bvid: str | None = None
    interest_tag: str | None = None
    english_level: str | None = None
    embed_word: str | None = None
    embed_timestamp_sec: float | None = None
    oral_audio_url: str | None = None
    transcript: str | None = None
    like_count: int
    comment_count: int = 0
    liked_by_me: bool = False
    author_name: str
    author_id: int
    author_level: str | None = None
    author_avatar: dict[str, str] = Field(default_factory=dict)
    created_at: datetime
    bilibili_open_url: str | None = None
    challenge_opens: int = 0
    challenge_completes: int = 0
    meta: dict[str, Any] = Field(default_factory=dict)


class CommunityPostCreate(BaseModel):
    kind: PostKind
    title: str = Field(default="", max_length=200)
    body: str = Field(default="", max_length=4000)
    link_url: str | None = Field(default=None, max_length=1024)
    link_title: str | None = Field(default=None, max_length=512)
    link_cover: str | None = Field(default=None, max_length=1024)
    embed_word: str | None = Field(default=None, max_length=64)
    embed_timestamp_sec: float | None = Field(default=None, ge=0, le=86400)
    oral_audio_url: str | None = Field(default=None, max_length=1024)
    oral_book_id: str | None = Field(default=None, max_length=64)
    oral_key: str | None = Field(default=None, max_length=128)
    transcript: str | None = Field(default=None, max_length=8000)
    reference_line: str | None = Field(default=None, max_length=500)
    meta: dict[str, Any] = Field(default_factory=dict)


class CommunityCommentOut(BaseModel):
    id: int
    post_id: int
    body: str
    author_name: str
    author_id: int
    mirrored_to_bilibili: bool = False
    created_at: datetime


class CommunityCommentCreate(BaseModel):
    body: str = Field(min_length=1, max_length=2000)
    mirror_to_bilibili: bool = False


class ReclassifyRequestIn(BaseModel):
    interest_tag: str = Field(min_length=1, max_length=32)
    english_level: str = Field(min_length=1, max_length=16)
    reason: str = Field(default="", max_length=500)


class ReclassifyRequestOut(BaseModel):
    id: int
    post_id: int
    suggested_interest_tag: str
    suggested_english_level: str
    reason: str
    status: str
    created_at: datetime


class ReclassifyReviewIn(BaseModel):
    approve: bool
    note: str = Field(default="", max_length=500)


def _bilibili_open_url(bvid: str | None, link_url: str | None) -> str | None:
    if bvid:
        return f"https://www.bilibili.com/video/{bvid}"
    if link_url and _host_is_bilibili(urlparse(link_url).netloc.split("@")[-1].split(":")[0]):
        return link_url
    return None


def _is_challenge_post(post: CommunityPost) -> bool:
    url = (post.link_url or "").strip()
    return bool(url.startswith("/community/explore/cafe/")) and post.kind in {
        "learning_result",
        "method",
        "question",
    }


def _post_meta(post: CommunityPost) -> dict[str, Any]:
    try:
        data = json.loads(getattr(post, "meta_json", None) or "{}")
    except Exception:
        return {}
    return data if isinstance(data, dict) else {}


def _build_meta_json(
    *,
    embed_word: str | None,
    embed_timestamp_sec: float | None,
    oral_audio_url: str | None = None,
    oral_book_id: str | None = None,
    oral_key: str | None = None,
    transcript: str | None = None,
    reference_line: str | None = None,
    extra: dict[str, Any] | None = None,
) -> str:
    meta: dict[str, Any] = {}
    if isinstance(extra, dict):
        for key, value in extra.items():
            if value is None:
                continue
            meta[str(key)[:64]] = value
    word = (embed_word or "").strip().lower()
    if word:
        meta["embed_word"] = word[:64]
    if embed_timestamp_sec is not None:
        meta["embed_timestamp_sec"] = float(embed_timestamp_sec)
    audio = (oral_audio_url or "").strip()
    if audio.startswith("http://") or audio.startswith("https://") or audio.startswith("/media/"):
        meta["oral_audio_url"] = audio[:1024]
    book = (oral_book_id or "").strip()
    if book:
        meta["oral_book_id"] = book[:64]
    key = (oral_key or "").strip()
    if key:
        meta["oral_key"] = key[:128]
    text = (transcript or "").strip()
    if text:
        meta["transcript"] = text[:8000]
    ref = (reference_line or "").strip()
    if ref:
        meta["reference_line"] = ref[:500]
    return json.dumps(meta, ensure_ascii=False)


def _serialize_post(
    post: CommunityPost,
    *,
    author: User | None,
    author_level: str | None,
    liked_by_me: bool,
    author_avatar: dict[str, str] | None = None,
    challenge_opens: int = 0,
    challenge_completes: int = 0,
) -> CommunityPostOut:
    kind = _normalize_kind(post.kind)
    bvid = post.bvid or extract_bvid(post.link_url or "")
    meta = _post_meta(post)
    embed_word = str(meta.get("embed_word") or "").strip() or None
    embed_ts = meta.get("embed_timestamp_sec")
    try:
        embed_timestamp = float(embed_ts) if embed_ts is not None else None
    except (TypeError, ValueError):
        embed_timestamp = None
    oral_audio = str(meta.get("oral_audio_url") or "").strip() or None
    transcript = str(meta.get("transcript") or "").strip() or None
    return CommunityPostOut(
        id=post.id,
        kind=kind,
        title=post.title or "",
        body=post.body or "",
        link_url=post.link_url,
        link_title=post.link_title,
        link_cover=post.link_cover,
        bvid=bvid,
        interest_tag=post.interest_tag,
        english_level=post.english_level,
        embed_word=embed_word,
        embed_timestamp_sec=embed_timestamp,
        oral_audio_url=oral_audio,
        transcript=transcript,
        like_count=int(post.like_count or 0),
        comment_count=int(post.comment_count or 0),
        liked_by_me=liked_by_me,
        author_name=_public_name(author) if author else "学员",
        author_id=post.user_id,
        author_avatar=author_avatar or {},
        author_level=author_level,
        created_at=post.created_at,
        bilibili_open_url=_bilibili_open_url(bvid, post.link_url),
        challenge_opens=challenge_opens,
        challenge_completes=challenge_completes,
        meta=meta,
    )


class StudyStatsIn(BaseModel):
    day: str = Field(min_length=10, max_length=10)
    study_seconds: int = Field(ge=0, le=86400)
    vocab_count: int | None = Field(default=None, ge=0, le=500000)
    video_count: int | None = Field(default=None, ge=0, le=5000)
    video_seconds: int | None = Field(default=None, ge=0, le=86400)
    reading_seconds: int | None = Field(default=None, ge=0, le=86400)
    vocab_seconds: int | None = Field(default=None, ge=0, le=86400)
    vocab_learned_count: int | None = Field(default=None, ge=0, le=50000)


class StudyStatsOut(BaseModel):
    day: str
    study_seconds: int
    vocab_count: int
    video_count: int = 0
    video_seconds: int = 0
    reading_seconds: int = 0
    vocab_seconds: int = 0
    vocab_learned_count: int = 0


class LeaderboardEntryOut(BaseModel):
    rank: int
    user_id: int
    display_name: str
    value: int
    english_level: str | None = None
    is_me: bool = False


class SimilarUserOut(BaseModel):
    user_id: int
    display_name: str
    english_level: str | None = None
    shared_tags: list[str]
    looking_for_partner: bool
    vocab_count: int
    overlap_score: int


class HotShareOut(BaseModel):
    link_url: str
    link_title: str | None = None
    link_cover: str | None = None
    share_count: int
    latest_body: str | None = None


class ContentEngageIn(BaseModel):
    day: str = Field(min_length=10, max_length=10)
    content_type: Literal["video", "book"] = "video"
    content_key: str = Field(min_length=1, max_length=256)
    title: str = Field(default="", max_length=300)
    cover_url: str = Field(default="", max_length=1024)
    open_url: str = Field(default="", max_length=1024)
    source: str = Field(default="import", max_length=32)


class HotTodayItemOut(BaseModel):
    rank: int
    content_type: str
    content_key: str
    title: str
    cover_url: str = ""
    open_url: str = ""
    source: str = "import"
    learner_count: int
    sample_learners: list[str] = Field(default_factory=list)


class HotCreatorOut(BaseModel):
    source: str
    creator_id: str
    display_name: str
    profile_url: str | None = None
    follower_count: int


class VocabPkCreate(BaseModel):
    opponent_id: int


class VocabPkOut(BaseModel):
    id: int
    status: str
    challenger_id: int
    challenger_name: str
    opponent_id: int
    opponent_name: str
    challenger_vocab: int
    opponent_vocab: int
    winner_id: int | None = None
    created_at: datetime
    i_am_opponent: bool = False
    i_am_challenger: bool = False


def _host_is_bilibili(host: str) -> bool:
    h = (host or "").lower().removeprefix("www.")
    return h == "bilibili.com" or h.endswith(".bilibili.com") or h == "b23.tv"


def _host_is_youtube(host: str) -> bool:
    h = (host or "").lower().removeprefix("www.")
    return h in {"youtube.com", "youtu.be", "m.youtube.com", "youtube-nocookie.com"} or h.endswith(
        ".youtube.com"
    )


def _normalize_share_link(url: str) -> str:
    """Community share_link: Bilibili only (YouTube temporarily unsupported)."""
    text = (url or "").strip()
    if not text:
        return ""
    parsed = urlparse(text)
    if parsed.scheme not in {"http", "https"}:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="link_url must be http(s)",
        )
    host = parsed.netloc.split("@")[-1].split(":")[0]
    if _host_is_youtube(host):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="因政策原因，暂时不支持分享 YouTube 视频，请改用 B 站链接",
        )
    if not _host_is_bilibili(host):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="目前仅支持分享 B 站视频链接（bilibili.com / b23.tv）",
        )
    return text


@router.get("/me", response_model=CommunityProfileOut)
async def get_my_profile(
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityProfileOut:
    profile = await _ensure_profile(db, user)
    await db.commit()
    return _profile_out(
        profile,
        vocab_count=await _vocab_count(db, user.id),
        credit_score=await _credit_score(db, user.id),
    )


@router.put("/me", response_model=CommunityProfileOut)
async def update_my_profile(
    payload: CommunityProfileUpdate,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityProfileOut:
    profile = await _ensure_profile(db, user)
    if payload.bio is not None:
        profile.bio = payload.bio.strip()
    if payload.looking_for_partner is not None:
        profile.looking_for_partner = 1 if payload.looking_for_partner else 0
    if payload.show_on_leaderboard is not None:
        profile.show_on_leaderboard = 1 if payload.show_on_leaderboard else 0
    if payload.english_level is not None:
        profile.english_level = payload.english_level.strip() or None
        pref = (
            await db.execute(
                select(UserPreference).where(UserPreference.user_id == user.id)
            )
        ).scalar_one_or_none()
        if pref is not None and profile.english_level:
            pref.level = profile.english_level
    await db.commit()
    await db.refresh(profile)
    return _profile_out(
        profile,
        vocab_count=await _vocab_count(db, user.id),
        credit_score=await _credit_score(db, user.id),
    )


@router.get("/feed", response_model=list[CommunityPostOut])
async def community_feed(
    kind: PostKind | None = None,
    before: int | None = None,
    following: bool = False,
    bookmarked: bool = False,
    author_id: int | None = Query(default=None, ge=1),
    limit: int = Query(default=40, ge=1, le=100),
    db: AsyncSession = Depends(get_db),
    user: User | None = Depends(get_current_user_optional),
) -> list[CommunityPostOut]:
    if (following or bookmarked) and user is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Not authenticated")

    # Product complaints are private (/api/feedback); never list in public feed.
    filters = [
        CommunityPost.status == "visible",
        CommunityPost.kind != "feedback",
    ]
    if user is not None:
        filters.append(CommunityPost.user_id.not_in(blocked_ids(user.id)))
    stmt: Select[tuple[CommunityPost]] = (
        select(CommunityPost)
        .where(*filters)
        .order_by(CommunityPost.id.desc())
        .limit(limit)
    )
    if before:
        stmt = stmt.where(CommunityPost.id < before)
    if author_id is not None:
        stmt = stmt.where(CommunityPost.user_id == author_id)
    if following:
        from app.models import CommunityFollow
        assert user is not None
        stmt = stmt.where(CommunityPost.user_id.in_(select(CommunityFollow.target_id).where(CommunityFollow.user_id == user.id)))
    if bookmarked:
        from app.models import CommunityBookmark
        assert user is not None
        stmt = stmt.where(CommunityPost.id.in_(select(CommunityBookmark.post_id).where(CommunityBookmark.user_id == user.id)))
    if kind is not None:
        if kind == "feedback":
            return []
        stmt = stmt.where(CommunityPost.kind == kind)
    posts = list((await db.execute(stmt)).scalars().all())
    if not posts:
        return []

    author_ids = {p.user_id for p in posts}
    users = {
        u.id: u
        for u in (
            await db.execute(select(User).where(User.id.in_(author_ids)))
        ).scalars().all()
    }
    prefs = {
        p.user_id: p
        for p in (
            await db.execute(
                select(UserPreference).where(UserPreference.user_id.in_(author_ids))
            )
        ).scalars().all()
    }
    liked_ids: set[int] = set()
    if user is not None:
        liked_ids = {
            row.post_id
            for row in (
                await db.execute(
                    select(CommunityPostLike).where(
                        CommunityPostLike.user_id == user.id,
                        CommunityPostLike.post_id.in_([p.id for p in posts]),
                    )
                )
            ).scalars().all()
        }
    avatar_rows = (await db.execute(select(UserAvatarLoadout).where(UserAvatarLoadout.user_id.in_(author_ids)))).scalars().all()
    post_ids = [p.id for p in posts]
    stats = {
        s.post_id: s
        for s in (
            await db.execute(
                select(ChallengePostStat).where(ChallengePostStat.post_id.in_(post_ids))
            )
        ).scalars().all()
    }

    def _rank_key(post: CommunityPost) -> tuple:
        if _is_challenge_post(post):
            s = stats.get(post.id)
            completes = int(s.completes) if s else 0
            opens = int(s.opens) if s else 0
            return (0, -completes, -opens, -post.id)
        return (1, 0, 0, -post.id)

    posts.sort(key=_rank_key)
    out: list[CommunityPostOut] = []
    for post in posts:
        author = users.get(post.user_id)
        pref = prefs.get(post.user_id)
        s = stats.get(post.id)
        out.append(
            _serialize_post(
                post,
                author=author,
                author_level=pref.level if pref else None,
                liked_by_me=post.id in liked_ids,
                author_avatar={r.slot: r.sku for r in avatar_rows if r.user_id == post.user_id},
                challenge_opens=int(s.opens) if s else 0,
                challenge_completes=int(s.completes) if s else 0,
            )
        )
    return out


class ChallengeEventIn(BaseModel):
    event: Literal["open", "complete"]


@router.post("/posts/{post_id}/challenge-event")
async def challenge_event(
    post_id: int,
    payload: ChallengeEventIn,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict:
    """Deprecated: cafe adventure / challenge counters are retired."""
    _ = (post_id, payload, db, user)
    raise HTTPException(
        status_code=status.HTTP_410_GONE,
        detail="探索关卡已下线，请改用练习成果帖或素材包",
    )


@router.post("/posts", response_model=CommunityPostOut, status_code=201)
async def create_post(
    payload: CommunityPostCreate,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityPostOut:
    recent_posts = await db.scalar(select(func.count()).select_from(CommunityPost).where(CommunityPost.user_id == user.id, CommunityPost.created_at >= datetime.now(timezone.utc) - timedelta(days=1)))
    if recent_posts >= 10:
        raise HTTPException(429, "每天最多发布10条内容")
    kind = payload.kind
    title = (payload.title or "").strip()
    body = (payload.body or "").strip()
    link_url = None
    link_title = payload.link_title
    bvid: str | None = None
    interest_tag: str | None = None
    english_level: str | None = None

    if kind == "share_bilibili":
        if not payload.link_url:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="分享 B 站视频需要填写链接",
            )
        link_url = _normalize_share_link(payload.link_url)
        bvid = extract_bvid(link_url)
        if not bvid:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="无法识别 BV 号，请粘贴完整 B 站视频链接",
            )
        if not link_title:
            link_title = bvid
        if not title:
            title = "分享了一个 B 站学习视频"
        interest_tag, english_level = classify_share_text(
            title=title, body=body, link_title=link_title or ""
        )
    elif kind == "share_netdisk":
        provider = netdisk_share_provider(payload.link_url or "")
        if provider is None:
            raise HTTPException(400, "请填写支持的网盘 HTTPS 分享链接")
        resource_type = str(payload.meta.get("resource_type") or "other")
        if resource_type not in {"ebook", "audio", "video", "other"}:
            raise HTTPException(400, "不支持的资源类型")
        share_code = str(payload.meta.get("share_code") or urlparse(payload.link_url).query or "").strip()
        if share_code.startswith("pwd="):
            share_code = share_code[4:].split("&", 1)[0]
        if len(share_code) > 32 or any(char.isspace() for char in share_code):
            raise HTTPException(400, "提取码格式无效")
        link_url = payload.link_url.strip()
        title = title or "分享了一份英语学习资源"
        link_title = link_title or title
        interest_tag, english_level = classify_share_text(
            title=title, body=body, link_title=link_title
        )
    elif kind == "team_invite":
        if not title and not body:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="组队邀请需要标题或内容",
            )
        if not title:
            title = "组队邀请"
        pref = (
            await db.execute(
                select(UserPreference).where(UserPreference.user_id == user.id)
            )
        ).scalar_one_or_none()
        english_level = pref.level if pref else "A2"
        tags = _parse_tags(pref.tags_json if pref else None)
        interest_tag = tags[0] if tags else "daily"
        profile = await _ensure_profile(db, user)
        profile.looking_for_partner = 1
    elif kind == "feedback":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="意见反馈已改为私密提交，请从首页「意见反馈」入口发送（仅运营可见）",
        )
    elif kind in _OUTPUT_KINDS:
        if not title and not body:
            raise HTTPException(status_code=400, detail="请填写标题或内容")
        title = title or _OUTPUT_DEFAULT_TITLE[kind]
        link_url = _attach_output_link(payload.link_url)
    else:
        raise HTTPException(status_code=400, detail="unsupported post kind")

    post = CommunityPost(
        user_id=user.id,
        kind=kind,
        title=title,
        body=body,
        link_url=link_url,
        link_title=link_title,
        link_cover=payload.link_cover,
        bvid=bvid,
        interest_tag=interest_tag,
        english_level=english_level,
        meta_json=_build_meta_json(
            embed_word=payload.embed_word,
            embed_timestamp_sec=payload.embed_timestamp_sec,
            oral_audio_url=payload.oral_audio_url,
            oral_book_id=payload.oral_book_id,
            oral_key=payload.oral_key,
            transcript=payload.transcript,
            reference_line=payload.reference_line,
            extra={
                "netdisk_provider": netdisk_share_provider(link_url or "") or "",
                "resource_type": str(payload.meta.get("resource_type") or "other"),
                "share_code": share_code,
            } if kind == "share_netdisk" else payload.meta,
        ),
    )
    db.add(post)
    await db.commit()
    await db.refresh(post)
    pref = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
    ).scalar_one_or_none()
    return _serialize_post(
        post,
        author=user,
        author_level=pref.level if pref else None,
        liked_by_me=False,
    )


def _resolve_oral_audio_path(meta: dict[str, Any]) -> Path | None:
    from app.services import content_media as cm

    book_id = str(meta.get("oral_book_id") or "").strip()
    key = str(meta.get("oral_key") or "").strip()
    if book_id and key:
        root = cm.namespace_root("oral")
        bid = cm.sanitize_segment(book_id, fallback="book")
        kid = cm.sanitize_segment(key, fallback="item")
        for ext in (".wav", ".m4a", ".mp3", ".aac", ".ogg", ".opus"):
            candidate = root / bid / f"{kid}{ext}"
            if candidate.is_file():
                return candidate
    url = str(meta.get("oral_audio_url") or "").strip()
    marker = "/media/oral/"
    if marker in url:
        rel = url.split(marker, 1)[1].split("?", 1)[0]
        candidate = cm.media_cache_root() / "oral" / rel
        if candidate.is_file():
            return candidate
    return None


@router.post("/posts/{post_id}/transcribe", response_model=CommunityPostOut)
async def transcribe_post(
    post_id: int,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityPostOut:
    """Server ASR for shadowing / oral posts stored under ECS oral namespace."""
    post = (
        await db.execute(select(CommunityPost).where(CommunityPost.id == post_id))
    ).scalar_one_or_none()
    if post is None or post.status != "visible":
        raise HTTPException(status_code=404, detail="post not found")
    if post.user_id != user.id:
        raise HTTPException(status_code=403, detail="只能转写自己的跟读投稿")
    meta = _post_meta(post)
    if str(meta.get("transcript") or "").strip():
        author = (
            await db.execute(select(User).where(User.id == post.user_id))
        ).scalar_one_or_none()
        pref = (
            await db.execute(
                select(UserPreference).where(UserPreference.user_id == post.user_id)
            )
        ).scalar_one_or_none()
        return _serialize_post(
            post,
            author=author,
            author_level=pref.level if pref else None,
            liked_by_me=False,
        )
    audio_path = _resolve_oral_audio_path(meta)
    if audio_path is None:
        raise HTTPException(400, "帖子没有可转写的 ECS 跟读音频")
    from app.services.compute_routing import (
        cloud_asr_online_allowed,
        online_asr_provider,
    )

    asr_provider = online_asr_provider()
    if asr_provider == "off":
        raise HTTPException(403, "在线 ASR 已关闭（算力链路）")
    if asr_provider == "local_gpu" or not cloud_asr_online_allowed():
        raise HTTPException(
            403,
            "在线 ASR 已切到本机 Whisper；请用 GPU worker 批处理，或后台改回百炼",
        )
    api_key = (settings.dashscope_api_key or "").strip()
    if not api_key:
        raise HTTPException(503, "服务端未配置 DASHSCOPE_API_KEY，无法转写")
    from app.asr_dashscope import transcribe_file_to_srt

    try:
        srt = await transcribe_file_to_srt(audio_path, api_key=api_key)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(502, f"转写失败：{exc}") from exc
    # Flatten SRT cues into plain transcript for learners.
    lines: list[str] = []
    for block in srt.split("\n\n"):
        parts = [ln.strip() for ln in block.splitlines() if ln.strip()]
        if len(parts) >= 3:
            lines.append(" ".join(parts[2:]))
        elif len(parts) == 1 and "-->" not in parts[0] and not parts[0].isdigit():
            lines.append(parts[0])
    transcript = " ".join(lines).strip() or srt.strip()
    meta["transcript"] = transcript[:8000]
    meta["transcript_srt"] = srt[:12000]
    post.meta_json = json.dumps(meta, ensure_ascii=False)
    await db.commit()
    await db.refresh(post)
    author = (
        await db.execute(select(User).where(User.id == post.user_id))
    ).scalar_one_or_none()
    pref = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id == post.user_id)
        )
    ).scalar_one_or_none()
    return _serialize_post(
        post,
        author=author,
        author_level=pref.level if pref else None,
        liked_by_me=False,
    )


@router.post("/posts/{post_id}/like", response_model=CommunityPostOut)
async def like_post(
    post_id: int,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityPostOut:
    post = (
        await db.execute(select(CommunityPost).where(CommunityPost.id == post_id))
    ).scalar_one_or_none()
    if post is None or post.status != "visible":
        raise HTTPException(status_code=404, detail="post not found")

    existing = (
        await db.execute(
            select(CommunityPostLike).where(
                CommunityPostLike.post_id == post_id,
                CommunityPostLike.user_id == user.id,
            )
        )
    ).scalar_one_or_none()
    liked = True
    if existing is None:
        db.add(CommunityPostLike(post_id=post_id, user_id=user.id))
        post.like_count = int(post.like_count or 0) + 1
        await notice(db, post.user_id, user.id, f"like:{post.id}:{user.id}", f"{_public_name(user)}赞了你的帖子", post.id)
    else:
        await db.delete(existing)
        post.like_count = max(0, int(post.like_count or 0) - 1)
        liked = False
    await db.commit()
    await db.refresh(post)
    author = (
        await db.execute(select(User).where(User.id == post.user_id))
    ).scalar_one_or_none()
    pref = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id == post.user_id)
        )
    ).scalar_one_or_none()
    return _serialize_post(
        post,
        author=author,
        author_level=pref.level if pref else None,
        liked_by_me=liked,
    )


@router.post("/study-stats", response_model=StudyStatsOut)
async def upsert_study_stats(
    payload: StudyStatsIn,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> StudyStatsOut:
    if not _DAY_RE.match(payload.day):
        raise HTTPException(status_code=400, detail="day must be YYYY-MM-DD")
    vocab = (
        payload.vocab_count
        if payload.vocab_count is not None
        else await _vocab_count(db, user.id)
    )
    row = (
        await db.execute(
            select(UserStudyStatsDaily).where(
                UserStudyStatsDaily.user_id == user.id,
                UserStudyStatsDaily.day == payload.day,
            )
        )
    ).scalar_one_or_none()
    def _max_opt(current: int, incoming: int | None) -> int:
        if incoming is None:
            return current
        return max(current, int(incoming))

    if row is None:
        row = UserStudyStatsDaily(
            user_id=user.id,
            day=payload.day,
            study_seconds=payload.study_seconds,
            vocab_count=vocab,
            video_count=int(payload.video_count or 0),
            video_seconds=int(payload.video_seconds or 0),
            reading_seconds=int(payload.reading_seconds or 0),
            vocab_seconds=int(payload.vocab_seconds or 0),
            vocab_learned_count=int(payload.vocab_learned_count or 0),
        )
        db.add(row)
    else:
        # Keep the max so concurrent devices don't shrink reported time.
        row.study_seconds = max(int(row.study_seconds or 0), payload.study_seconds)
        row.vocab_count = max(int(row.vocab_count or 0), vocab)
        row.video_count = _max_opt(int(row.video_count or 0), payload.video_count)
        row.video_seconds = _max_opt(
            int(row.video_seconds or 0), payload.video_seconds
        )
        row.reading_seconds = _max_opt(
            int(row.reading_seconds or 0), payload.reading_seconds
        )
        row.vocab_seconds = _max_opt(
            int(row.vocab_seconds or 0), payload.vocab_seconds
        )
        row.vocab_learned_count = _max_opt(
            int(row.vocab_learned_count or 0), payload.vocab_learned_count
        )
    await _ensure_profile(db, user)
    await db.commit()
    await db.refresh(row)
    return StudyStatsOut(
        day=row.day,
        study_seconds=int(row.study_seconds or 0),
        vocab_count=int(row.vocab_count or 0),
        video_count=int(row.video_count or 0),
        video_seconds=int(row.video_seconds or 0),
        reading_seconds=int(row.reading_seconds or 0),
        vocab_seconds=int(row.vocab_seconds or 0),
        vocab_learned_count=int(row.vocab_learned_count or 0),
    )


def _star_metric_value(row: UserStudyStatsDaily, metric: str) -> int:
    if metric == "video_count":
        return int(row.video_count or 0)
    if metric == "video_seconds":
        return int(row.video_seconds or 0)
    if metric == "reading_seconds":
        return int(row.reading_seconds or 0)
    if metric == "vocab_seconds":
        return int(row.vocab_seconds or 0)
    if metric == "vocab_learned":
        return int(row.vocab_learned_count or 0)
    if metric in ("study_today", "study_week", "study_month", "study_year"):
        return int(row.study_seconds or 0)
    return 0


@router.get("/leaderboard", response_model=list[LeaderboardEntryOut])
async def leaderboard(
    metric: LeaderboardMetric = "study_week",
    period: LeaderboardPeriod = Query(default="day"),
    limit: int = Query(default=30, ge=1, le=100),
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[LeaderboardEntryOut]:
    today_d = date.today()
    today = today_d.isoformat()
    week_start = (today_d - timedelta(days=6)).isoformat()
    month_start = today_d.replace(day=1).isoformat()
    year_start = today_d.replace(month=1, day=1).isoformat()

    visible_ids = {
        p.user_id
        for p in (
            await db.execute(
                select(CommunityProfile).where(
                    CommunityProfile.show_on_leaderboard == 1
                )
            )
        ).scalars().all()
    }
    # Users without a profile default to visible.
    all_user_ids = set((await db.execute(select(User.id))).scalars().all())
    profile_ids = set(
        (await db.execute(select(CommunityProfile.user_id))).scalars().all()
    )
    for uid in all_user_ids - profile_ids:
        visible_ids.add(uid)

    scores: dict[int, int] = defaultdict(int)
    star_metrics = {
        "video_count",
        "video_seconds",
        "reading_seconds",
        "vocab_seconds",
        "vocab_learned",
    }
    if metric == "study_today":
        rows = (
            await db.execute(
                select(UserStudyStatsDaily).where(UserStudyStatsDaily.day == today)
            )
        ).scalars().all()
        for row in rows:
            if row.user_id in visible_ids:
                scores[row.user_id] = int(row.study_seconds or 0)
    elif metric in star_metrics:
        # day / month / year aggregate for 学习之星 boards
        if period == "month":
            day_from = month_start
        elif period == "year":
            day_from = year_start
        else:
            day_from = today
        if period == "day":
            rows = (
                await db.execute(
                    select(UserStudyStatsDaily).where(
                        UserStudyStatsDaily.day == today
                    )
                )
            ).scalars().all()
            for row in rows:
                if row.user_id in visible_ids:
                    scores[row.user_id] = _star_metric_value(row, metric)
        else:
            rows = (
                await db.execute(
                    select(UserStudyStatsDaily).where(
                        UserStudyStatsDaily.day >= day_from
                    )
                )
            ).scalars().all()
            for row in rows:
                if row.user_id in visible_ids:
                    scores[row.user_id] += _star_metric_value(row, metric)
    elif metric == "study_week":
        rows = (
            await db.execute(
                select(UserStudyStatsDaily).where(
                    UserStudyStatsDaily.day >= week_start
                )
            )
        ).scalars().all()
        for row in rows:
            if row.user_id in visible_ids:
                scores[row.user_id] += int(row.study_seconds or 0)
    elif metric == "study_month":
        rows = (
            await db.execute(
                select(UserStudyStatsDaily).where(
                    UserStudyStatsDaily.day >= month_start
                )
            )
        ).scalars().all()
        for row in rows:
            if row.user_id in visible_ids:
                scores[row.user_id] += int(row.study_seconds or 0)
    elif metric == "study_year":
        rows = (
            await db.execute(
                select(UserStudyStatsDaily).where(
                    UserStudyStatsDaily.day >= year_start
                )
            )
        ).scalars().all()
        for row in rows:
            if row.user_id in visible_ids:
                scores[row.user_id] += int(row.study_seconds or 0)
    else:
        # vocab: prefer latest study-stats snapshot, else live count
        latest_day_sub = (
            select(
                UserStudyStatsDaily.user_id,
                func.max(UserStudyStatsDaily.day).label("max_day"),
            )
            .group_by(UserStudyStatsDaily.user_id)
            .subquery()
        )
        latest_rows = (
            await db.execute(
                select(UserStudyStatsDaily).join(
                    latest_day_sub,
                    (UserStudyStatsDaily.user_id == latest_day_sub.c.user_id)
                    & (UserStudyStatsDaily.day == latest_day_sub.c.max_day),
                )
            )
        ).scalars().all()
        for row in latest_rows:
            if row.user_id in visible_ids and int(row.vocab_count or 0) > 0:
                scores[row.user_id] = int(row.vocab_count or 0)
        # Fill gaps with live vocab counts for users with items but no stats.
        missing = visible_ids - set(scores.keys())
        if missing:
            live = (
                await db.execute(
                    select(VocabItem.user_id, func.count())
                    .where(VocabItem.user_id.in_(missing))
                    .group_by(VocabItem.user_id)
                )
            ).all()
            for uid, cnt in live:
                scores[int(uid)] = int(cnt or 0)

    ranked = sorted(scores.items(), key=lambda kv: kv[1], reverse=True)
    ranked = [(uid, val) for uid, val in ranked if val > 0][:limit]
    if not ranked:
        return []

    users = {
        u.id: u
        for u in (
            await db.execute(
                select(User).where(User.id.in_([uid for uid, _ in ranked]))
            )
        ).scalars().all()
    }
    prefs = {
        p.user_id: p
        for p in (
            await db.execute(
                select(UserPreference).where(
                    UserPreference.user_id.in_([uid for uid, _ in ranked])
                )
            )
        ).scalars().all()
    }
    out: list[LeaderboardEntryOut] = []
    for idx, (uid, value) in enumerate(ranked, start=1):
        u = users.get(uid)
        if u is None:
            continue
        pref = prefs.get(uid)
        out.append(
            LeaderboardEntryOut(
                rank=idx,
                user_id=uid,
                display_name=_public_name(u),
                value=value,
                english_level=pref.level if pref else None,
                is_me=uid == user.id,
            )
        )
    return out


@router.get("/similar-users", response_model=list[SimilarUserOut])
async def similar_users(
    limit: int = Query(default=20, ge=1, le=50),
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[SimilarUserOut]:
    my_pref = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id == user.id)
        )
    ).scalar_one_or_none()
    my_tags = set(_parse_tags(my_pref.tags_json if my_pref else None))
    my_level = my_pref.level if my_pref else "A2"

    others = (
        await db.execute(
            select(UserPreference).where(UserPreference.user_id != user.id)
        )
    ).scalars().all()
    scored: list[tuple[int, int, list[str], str]] = []
    for pref in others:
        tags = _parse_tags(pref.tags_json)
        shared = sorted(my_tags.intersection(tags))
        score = len(shared) * 10
        if pref.level == my_level:
            score += 5
        if score <= 0:
            continue
        scored.append((pref.user_id, score, shared, pref.level))
    scored.sort(key=lambda row: row[1], reverse=True)
    scored = scored[:limit]
    if not scored:
        return []

    uids = [row[0] for row in scored]
    users = {
        u.id: u
        for u in (await db.execute(select(User).where(User.id.in_(uids)))).scalars().all()
    }
    profiles = {
        p.user_id: p
        for p in (
            await db.execute(
                select(CommunityProfile).where(CommunityProfile.user_id.in_(uids))
            )
        ).scalars().all()
    }
    vocab_rows = (
        await db.execute(
            select(VocabItem.user_id, func.count())
            .where(VocabItem.user_id.in_(uids))
            .group_by(VocabItem.user_id)
        )
    ).all()
    vocab_map = {int(uid): int(cnt) for uid, cnt in vocab_rows}

    out: list[SimilarUserOut] = []
    for uid, score, shared, level in scored:
        u = users.get(uid)
        if u is None:
            continue
        profile = profiles.get(uid)
        out.append(
            SimilarUserOut(
                user_id=uid,
                display_name=_public_name(u),
                english_level=level,
                shared_tags=shared,
                looking_for_partner=bool(
                    profile.looking_for_partner if profile else 0
                ),
                vocab_count=vocab_map.get(uid, 0),
                overlap_score=score,
            )
        )
    return out


@router.get("/hot-shares", response_model=list[HotShareOut])
async def hot_shares(
    limit: int = Query(default=20, ge=1, le=50),
    db: AsyncSession = Depends(get_db),
    user: User | None = Depends(get_current_user_optional),
) -> list[HotShareOut]:
    _ = user
    posts = (
        await db.execute(
            select(CommunityPost)
            .where(
                CommunityPost.kind.in_(("share_bilibili", "share_link")),
                CommunityPost.status == "visible",
                CommunityPost.link_url.is_not(None),
            )
            .order_by(CommunityPost.created_at.desc())
        )
    ).scalars().all()
    buckets: dict[str, dict[str, Any]] = {}
    for post in posts:
        url = (post.link_url or "").strip()
        if not url:
            continue
        host = urlparse(url).netloc.split("@")[-1].split(":")[0]
        if not _host_is_bilibili(host):
            continue
        bucket = buckets.get(url)
        if bucket is None:
            buckets[url] = {
                "link_url": url,
                "link_title": post.link_title,
                "link_cover": post.link_cover,
                "share_count": 1,
                "latest_body": post.body,
            }
        else:
            bucket["share_count"] += 1
            if not bucket.get("link_title") and post.link_title:
                bucket["link_title"] = post.link_title
            if not bucket.get("link_cover") and post.link_cover:
                bucket["link_cover"] = post.link_cover
    ranked = sorted(
        buckets.values(), key=lambda b: int(b["share_count"]), reverse=True
    )[:limit]
    return [HotShareOut(**row) for row in ranked]


@router.post("/content-engage")
async def report_content_engage(
    payload: ContentEngageIn,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> dict[str, Any]:
    if not _DAY_RE.match(payload.day):
        raise HTTPException(status_code=400, detail="day must be YYYY-MM-DD")
    key = payload.content_key.strip()[:256]
    if not key:
        raise HTTPException(status_code=400, detail="content_key required")
    title = (payload.title or "").strip()[:300]
    cover = (payload.cover_url or "").strip()[:1024]
    open_url = (payload.open_url or "").strip()[:1024]
    source = (payload.source or "import").strip()[:32] or "import"
    row = (
        await db.execute(
            select(CommunityContentEngage).where(
                CommunityContentEngage.user_id == user.id,
                CommunityContentEngage.day == payload.day,
                CommunityContentEngage.content_key == key,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        row = CommunityContentEngage(
            user_id=user.id,
            day=payload.day,
            content_type=payload.content_type,
            content_key=key,
            title=title,
            cover_url=cover,
            open_url=open_url,
            source=source,
        )
        db.add(row)
    else:
        row.content_type = payload.content_type
        if title:
            row.title = title
        if cover:
            row.cover_url = cover
        if open_url:
            row.open_url = open_url
        if source:
            row.source = source
    await db.commit()
    return {"ok": True, "content_key": key}


@router.get("/hot-today", response_model=list[HotTodayItemOut])
async def hot_today(
    content_type: Literal["video", "book", "all"] = "all",
    day: str | None = Query(default=None),
    limit: int = Query(default=30, ge=1, le=80),
    db: AsyncSession = Depends(get_db),
    user: User | None = Depends(get_current_user_optional),
) -> list[HotTodayItemOut]:
    _ = user
    target_day = day if day and _DAY_RE.match(day) else date.today().isoformat()
    stmt = select(CommunityContentEngage).where(
        CommunityContentEngage.day == target_day
    )
    if content_type in ("video", "book"):
        stmt = stmt.where(CommunityContentEngage.content_type == content_type)
    rows = list((await db.execute(stmt)).scalars().all())
    buckets: dict[str, dict[str, Any]] = {}
    learner_names: dict[str, list[str]] = defaultdict(list)
    user_ids = {r.user_id for r in rows}
    users = {
        u.id: u
        for u in (
            await db.execute(select(User).where(User.id.in_(user_ids or {-1})))
        )
        .scalars()
        .all()
    }
    for row in rows:
        key = row.content_key
        bucket = buckets.get(key)
        if bucket is None:
            buckets[key] = {
                "content_type": row.content_type,
                "content_key": key,
                "title": row.title or key,
                "cover_url": row.cover_url or "",
                "open_url": row.open_url or "",
                "source": row.source or "import",
                "learner_ids": {row.user_id},
            }
        else:
            bucket["learner_ids"].add(row.user_id)
            if not bucket.get("title") and row.title:
                bucket["title"] = row.title
            if not bucket.get("cover_url") and row.cover_url:
                bucket["cover_url"] = row.cover_url
            if not bucket.get("open_url") and row.open_url:
                bucket["open_url"] = row.open_url
        name = _public_name(users[row.user_id]) if row.user_id in users else ""
        if name and name not in learner_names[key] and len(learner_names[key]) < 3:
            learner_names[key].append(name)
    ranked = sorted(
        buckets.values(),
        key=lambda b: len(b["learner_ids"]),
        reverse=True,
    )[:limit]
    out: list[HotTodayItemOut] = []
    for idx, bucket in enumerate(ranked, start=1):
        out.append(
            HotTodayItemOut(
                rank=idx,
                content_type=str(bucket["content_type"]),
                content_key=str(bucket["content_key"]),
                title=str(bucket["title"]),
                cover_url=str(bucket.get("cover_url") or ""),
                open_url=str(bucket.get("open_url") or ""),
                source=str(bucket.get("source") or "import"),
                learner_count=len(bucket["learner_ids"]),
                sample_learners=learner_names.get(str(bucket["content_key"]), []),
            )
        )
    return out


@router.get("/hot-creators", response_model=list[HotCreatorOut])
async def hot_creators(
    limit: int = Query(default=20, ge=1, le=50),
    db: AsyncSession = Depends(get_db),
    user: User | None = Depends(get_current_user_optional),
) -> list[HotCreatorOut]:
    _ = user
    prefs = (await db.execute(select(UserPreference))).scalars().all()
    counter: Counter[tuple[str, str]] = Counter()
    meta: dict[tuple[str, str], dict[str, str | None]] = {}
    for pref in prefs:
        for creator in parse_followed_creators(pref.followed_creators_json):
            # Community hot list highlights Bilibili creators only.
            if creator.source != "bilibili":
                continue
            key = (creator.source, creator.creator_id)
            counter[key] += 1
            if key not in meta:
                meta[key] = {
                    "display_name": creator.display_name,
                    "profile_url": creator.profile_url,
                }
    out: list[HotCreatorOut] = []
    for (source, creator_id), count in counter.most_common(limit):
        info = meta.get((source, creator_id), {})
        out.append(
            HotCreatorOut(
                source=source,
                creator_id=creator_id,
                display_name=info.get("display_name") or creator_id,
                profile_url=info.get("profile_url"),
                follower_count=count,
            )
        )
    return out


@router.post("/pk", response_model=VocabPkOut, status_code=201)
async def create_pk(
    payload: VocabPkCreate,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> VocabPkOut:
    if payload.opponent_id == user.id:
        raise HTTPException(status_code=400, detail="cannot challenge yourself")
    opponent = (
        await db.execute(select(User).where(User.id == payload.opponent_id))
    ).scalar_one_or_none()
    if opponent is None:
        raise HTTPException(status_code=404, detail="opponent not found")

    my_vocab = await _vocab_count(db, user.id)
    challenge = VocabPkChallenge(
        challenger_id=user.id,
        opponent_id=opponent.id,
        status="pending",
        challenger_vocab=my_vocab,
        opponent_vocab=0,
    )
    db.add(challenge)
    await db.commit()
    await db.refresh(challenge)
    return VocabPkOut(
        id=challenge.id,
        status=challenge.status,
        challenger_id=user.id,
        challenger_name=_public_name(user),
        opponent_id=opponent.id,
        opponent_name=_public_name(opponent),
        challenger_vocab=my_vocab,
        opponent_vocab=0,
        winner_id=None,
        created_at=challenge.created_at,
        i_am_opponent=False,
        i_am_challenger=True,
    )


@router.post("/pk/{challenge_id}/accept", response_model=VocabPkOut)
async def accept_pk(
    challenge_id: int,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> VocabPkOut:
    challenge = (
        await db.execute(
            select(VocabPkChallenge).where(VocabPkChallenge.id == challenge_id)
        )
    ).scalar_one_or_none()
    if challenge is None:
        raise HTTPException(status_code=404, detail="challenge not found")
    if challenge.opponent_id != user.id:
        raise HTTPException(status_code=403, detail="not your challenge")
    if challenge.status != "pending":
        raise HTTPException(status_code=400, detail="challenge already resolved")

    opp_vocab = await _vocab_count(db, user.id)
    challenge.opponent_vocab = opp_vocab
    challenge.status = "completed"
    challenge.completed_at = datetime.now(timezone.utc)
    if challenge.challenger_vocab > opp_vocab:
        challenge.winner_id = challenge.challenger_id
    elif opp_vocab > challenge.challenger_vocab:
        challenge.winner_id = challenge.opponent_id
    else:
        challenge.winner_id = None
    await db.commit()
    await db.refresh(challenge)

    challenger = (
        await db.execute(select(User).where(User.id == challenge.challenger_id))
    ).scalar_one()
    return VocabPkOut(
        id=challenge.id,
        status=challenge.status,
        challenger_id=challenge.challenger_id,
        challenger_name=_public_name(challenger),
        opponent_id=challenge.opponent_id,
        opponent_name=_public_name(user),
        challenger_vocab=int(challenge.challenger_vocab or 0),
        opponent_vocab=int(challenge.opponent_vocab or 0),
        winner_id=challenge.winner_id,
        created_at=challenge.created_at,
        i_am_opponent=True,
        i_am_challenger=False,
    )


@router.get("/pk/mine", response_model=list[VocabPkOut])
async def my_pk_challenges(
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[VocabPkOut]:
    rows = (
        await db.execute(
            select(VocabPkChallenge)
            .where(
                (VocabPkChallenge.challenger_id == user.id)
                | (VocabPkChallenge.opponent_id == user.id)
            )
            .order_by(VocabPkChallenge.created_at.desc())
            .limit(40)
        )
    ).scalars().all()
    if not rows:
        return []
    uids = {r.challenger_id for r in rows} | {r.opponent_id for r in rows}
    users = {
        u.id: u
        for u in (await db.execute(select(User).where(User.id.in_(uids)))).scalars().all()
    }
    out: list[VocabPkOut] = []
    for row in rows:
        challenger = users.get(row.challenger_id)
        opponent = users.get(row.opponent_id)
        out.append(
            VocabPkOut(
                id=row.id,
                status=row.status,
                challenger_id=row.challenger_id,
                challenger_name=_public_name(challenger) if challenger else "学员",
                opponent_id=row.opponent_id,
                opponent_name=_public_name(opponent) if opponent else "学员",
                challenger_vocab=int(row.challenger_vocab or 0),
                opponent_vocab=int(row.opponent_vocab or 0),
                winner_id=row.winner_id,
                created_at=row.created_at,
                i_am_opponent=row.opponent_id == user.id,
                i_am_challenger=row.challenger_id == user.id,
            )
        )
    return out


@router.get("/posts/{post_id}/comments", response_model=list[CommunityCommentOut])
async def list_comments(
    post_id: int,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[CommunityCommentOut]:
    _ = user
    post = (
        await db.execute(select(CommunityPost).where(CommunityPost.id == post_id))
    ).scalar_one_or_none()
    if post is None or post.status != "visible":
        raise HTTPException(status_code=404, detail="post not found")
    rows = (
        await db.execute(
            select(CommunityComment)
            .where(CommunityComment.post_id == post_id, CommunityComment.user_id.not_in(blocked_ids(user.id)))
            .order_by(CommunityComment.created_at.asc())
            .limit(100)
        )
    ).scalars().all()
    if not rows:
        return []
    users = {
        u.id: u
        for u in (
            await db.execute(
                select(User).where(User.id.in_({r.user_id for r in rows}))
            )
        ).scalars().all()
    }
    return [
        CommunityCommentOut(
            id=row.id,
            post_id=row.post_id,
            body=row.body,
            author_name=_public_name(users[row.user_id])
            if row.user_id in users
            else "学员",
            author_id=row.user_id,
            mirrored_to_bilibili=bool(row.mirrored_to_bilibili),
            created_at=row.created_at,
        )
        for row in rows
    ]


@router.post(
    "/posts/{post_id}/comments",
    response_model=CommunityCommentOut,
    status_code=201,
)
async def create_comment(
    post_id: int,
    payload: CommunityCommentCreate,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> CommunityCommentOut:
    post = (
        await db.execute(select(CommunityPost).where(CommunityPost.id == post_id))
    ).scalar_one_or_none()
    if post is None or post.status != "visible":
        raise HTTPException(status_code=404, detail="post not found")
    recent_count = await db.scalar(select(func.count()).select_from(CommunityComment).where(CommunityComment.user_id == user.id, CommunityComment.created_at >= datetime.now(timezone.utc) - timedelta(hours=1)))
    if recent_count >= 30:
        raise HTTPException(429, "评论过于频繁，请稍后再试")
    body = payload.body.strip()
    if not body:
        raise HTTPException(status_code=400, detail="empty comment")

    mirrored = 0
    bili_rpid: str | None = None
    if payload.mirror_to_bilibili:
        kind = _normalize_kind(post.kind)
        bvid = post.bvid or extract_bvid(post.link_url or "")
        if kind != "share_bilibili" or not bvid:
            raise HTTPException(
                status_code=400,
                detail="仅 B 站视频帖可同步评论到 B 站",
            )
        pref = (
            await db.execute(
                select(UserPreference).where(UserPreference.user_id == user.id)
            )
        ).scalar_one_or_none()
        cookie = (pref.bilibili_cookie or "").strip() if pref else ""
        if not cookie:
            raise HTTPException(
                status_code=400,
                detail="请先在设置中授权 B 站 Cookie，再一键同步评论",
            )
        result = await post_video_reply(bvid=bvid, message=body, cookie=cookie)
        if not result.ok:
            raise HTTPException(status_code=400, detail=f"同步 B 站失败：{result.message}")
        mirrored = 1
        bili_rpid = str(result.bili_rpid) if result.bili_rpid else None

    row = CommunityComment(
        post_id=post_id,
        user_id=user.id,
        body=body,
        mirrored_to_bilibili=mirrored,
        bili_rpid=bili_rpid,
    )
    db.add(row)
    post.comment_count = int(post.comment_count or 0) + 1
    await db.flush()
    await notice(db, post.user_id, user.id, f"comment:{row.id}", f"{_public_name(user)}回复了你的帖子", post.id)
    await db.commit()
    await db.refresh(row)
    return CommunityCommentOut(
        id=row.id,
        post_id=row.post_id,
        body=row.body,
        author_name=_public_name(user),
        author_id=user.id,
        mirrored_to_bilibili=bool(row.mirrored_to_bilibili),
        created_at=row.created_at,
    )


@router.post(
    "/posts/{post_id}/reclassify",
    response_model=ReclassifyRequestOut,
    status_code=201,
)
async def request_reclassify(
    post_id: int,
    payload: ReclassifyRequestIn,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> ReclassifyRequestOut:
    post = (
        await db.execute(select(CommunityPost).where(CommunityPost.id == post_id))
    ).scalar_one_or_none()
    if post is None or post.status != "visible":
        raise HTTPException(status_code=404, detail="post not found")
    if _normalize_kind(post.kind) != "share_bilibili":
        raise HTTPException(status_code=400, detail="仅视频分享帖可申请重新归类")

    req = CommunityReclassifyRequest(
        post_id=post_id,
        user_id=user.id,
        suggested_interest_tag=payload.interest_tag.strip().lower(),
        suggested_english_level=payload.english_level.strip().upper(),
        reason=(payload.reason or "").strip(),
        status="pending",
    )
    db.add(req)
    await db.flush()

    # Collaborative auto-approve: 2+ pending votes with the same suggestion.
    twins = (
        await db.execute(
            select(CommunityReclassifyRequest).where(
                CommunityReclassifyRequest.post_id == post_id,
                CommunityReclassifyRequest.status == "pending",
                CommunityReclassifyRequest.suggested_interest_tag
                == req.suggested_interest_tag,
                CommunityReclassifyRequest.suggested_english_level
                == req.suggested_english_level,
            )
        )
    ).scalars().all()
    if len(twins) >= 2:
        post.interest_tag = req.suggested_interest_tag
        post.english_level = req.suggested_english_level
        now = datetime.now(timezone.utc)
        for twin in twins:
            twin.status = "approved"
            twin.reviewed_at = now
            twin.reviewed_by = user.id

    await db.commit()
    await db.refresh(req)
    return ReclassifyRequestOut(
        id=req.id,
        post_id=req.post_id,
        suggested_interest_tag=req.suggested_interest_tag,
        suggested_english_level=req.suggested_english_level,
        reason=req.reason or "",
        status=req.status,
        created_at=req.created_at,
    )


@router.get("/reclassify-requests", response_model=list[ReclassifyRequestOut])
async def list_reclassify_requests(
    status_filter: str = Query(default="pending", alias="status"),
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
) -> list[ReclassifyRequestOut]:
    _ = user
    rows = (
        await db.execute(
            select(CommunityReclassifyRequest)
            .where(CommunityReclassifyRequest.status == status_filter)
            .order_by(CommunityReclassifyRequest.created_at.desc())
            .limit(100)
        )
    ).scalars().all()
    return [
        ReclassifyRequestOut(
            id=r.id,
            post_id=r.post_id,
            suggested_interest_tag=r.suggested_interest_tag,
            suggested_english_level=r.suggested_english_level,
            reason=r.reason or "",
            status=r.status,
            created_at=r.created_at,
        )
        for r in rows
    ]


@router.post("/reclassify-requests/{request_id}/review", response_model=ReclassifyRequestOut)
async def review_reclassify_request(
    request_id: int,
    payload: ReclassifyReviewIn,
    db: AsyncSession = Depends(get_db),
    user: User = Depends(get_current_user),
    admin_token: str | None = Query(default=None),
) -> ReclassifyRequestOut:
    expected = (settings.community_admin_token or "").strip()
    provided = (admin_token or "").strip()
    if expected and provided != expected:
        raise HTTPException(status_code=403, detail="admin token required")
    if not expected:
        # No admin token configured: allow any logged-in reviewer (MVP ops).
        pass

    req = (
        await db.execute(
            select(CommunityReclassifyRequest).where(
                CommunityReclassifyRequest.id == request_id
            )
        )
    ).scalar_one_or_none()
    if req is None:
        raise HTTPException(status_code=404, detail="request not found")
    if req.status != "pending":
        raise HTTPException(status_code=400, detail="already reviewed")

    req.status = "approved" if payload.approve else "rejected"
    req.reviewed_by = user.id
    req.reviewed_at = datetime.now(timezone.utc)
    if payload.approve:
        post = (
            await db.execute(
                select(CommunityPost).where(CommunityPost.id == req.post_id)
            )
        ).scalar_one_or_none()
        if post is not None:
            post.interest_tag = req.suggested_interest_tag
            post.english_level = req.suggested_english_level
    await db.commit()
    await db.refresh(req)
    return ReclassifyRequestOut(
        id=req.id,
        post_id=req.post_id,
        suggested_interest_tag=req.suggested_interest_tag,
        suggested_english_level=req.suggested_english_level,
        reason=req.reason or "",
        status=req.status,
        created_at=req.created_at,
    )
