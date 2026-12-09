"""Word flashcard collection: cross-module word pool, cards, quota, grading."""

from __future__ import annotations

import asyncio
import logging
import secrets
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import SessionLocal, get_db
from app.deps import get_current_user
from app.models import (
    User,
    UserFlashcardQuota,
    WordCandidate,
    WordFlashcard,
    WordFlashcardAttempt,
)
from app.services import flashcard_illustration as art_svc
from app.services import flashcard_story as story_svc

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/flashcards", tags=["flashcards"])

_TZ = timezone(timedelta(hours=8))
_ALLOWED_MODULES = {"vocab", "video", "reading", "grammar"}
# PRD rate limit: max successful story creates per user per day_key.
_DAILY_SUCCESS_CAP = 6
_DAILY_CAP_DETAIL = "今日闪卡已达上限（每天最多 6 张），明天再来"


def _today() -> str:
    return datetime.now(_TZ).date().isoformat()


def _month_key(day_key: str) -> str:
    return (day_key or _today())[:7]


def _rarity_for_words(words: list[dict], modules: list[str]) -> str:
    """N/R/SR/SSR from word count + source diversity (visual collection tier)."""
    n = len(words)
    sources = {m for m in modules if m}
    if n >= 5 and len(sources) >= 2:
        return "SSR"
    if n >= 5:
        return "SR"
    if n >= 4:
        return "R"
    return "N"


def _card_out(row: WordFlashcard, image_url: str = "") -> dict:
    url = image_url or art_svc.url_for(row.image_key or "")
    return {
        "id": row.id,
        "day_key": row.day_key,
        "words": row.words or [],
        "story_zh": row.story_zh,
        "slots": row.story_slots or [],
        "plan": row.story_plan or {},
        "status": row.status,
        "rarity": (getattr(row, "rarity", None) or "N").strip() or "N",
        "image_url": url,
        "created_at": row.created_at.isoformat() if row.created_at else "",
    }


class CandidateIn(BaseModel):
    lemma: str = Field(min_length=1, max_length=80)
    pos: str | None = Field(default=None, max_length=24)
    ipa: str | None = Field(default=None, max_length=120)
    gloss: str | None = Field(default=None, max_length=200)
    module: str = Field(default="vocab", max_length=24)
    ref_id: str | None = Field(default=None, max_length=64)


class CreateCardIn(BaseModel):
    pool_ids: list[int] = Field(min_length=1, max_length=5)
    day_key: str | None = Field(default=None, max_length=10)


class AttemptIn(BaseModel):
    answer_en: str = Field(min_length=1, max_length=2000)


async def _quota(db: AsyncSession, user_id: int) -> UserFlashcardQuota:
    row = await db.get(UserFlashcardQuota, user_id)
    if row is None:
        row = UserFlashcardQuota(user_id=user_id, period_key=_month_key(_today()))
        db.add(row)
        await db.commit()
        await db.refresh(row)
    return row


def _quota_out(row: UserFlashcardQuota, today: str) -> dict:
    monthly_active = (
        row.plan == "monthly"
        and row.pass_expires is not None
        and row.pass_expires.replace(tzinfo=row.pass_expires.tzinfo or timezone.utc)
        > datetime.now(timezone.utc)
    )
    if row.period_key != _month_key(today):
        month_used = 0
    else:
        month_used = row.month_used
    return {
        "plan": "monthly" if monthly_active else "free",
        "free_used": row.free_used,
        "free_limit": row.free_limit,
        "free_left": max(0, row.free_limit - row.free_used),
        "month_used": month_used,
        "month_limit": row.month_limit,
        "month_left": max(0, row.month_limit - month_used),
        "pass_expires": row.pass_expires.isoformat() if row.pass_expires else "",
        "price_per_card": 0.8,
        "price_monthly": 9,
        "daily_limit": _DAILY_SUCCESS_CAP,
    }


async def _daily_created_count(
    db: AsyncSession, user_id: int, day_key: str
) -> int:
    value = await db.scalar(
        select(func.count())
        .select_from(WordFlashcard)
        .where(WordFlashcard.user_id == user_id, WordFlashcard.day_key == day_key)
    )
    return int(value or 0)


async def _refund_quota_once(session: AsyncSession, card: WordFlashcard) -> bool:
    """Refund the create charge once when illustration fails (PRD cost guardrail).

    Returns True if a refund was applied this call.
    """
    charge = (getattr(card, "quota_charge", None) or "").strip().lower()
    if charge in ("", "refunded"):
        return False
    if charge not in ("free", "monthly"):
        return False
    quota_row = await session.get(UserFlashcardQuota, card.user_id)
    if quota_row is None:
        card.quota_charge = "refunded"
        return False
    if charge == "monthly":
        quota_row.month_used = max(0, int(quota_row.month_used or 0) - 1)
    else:
        quota_row.free_used = max(0, int(quota_row.free_used or 0) - 1)
    card.quota_charge = "refunded"
    return True


async def _run_illustration(card_id: str) -> None:
    """Background: generate the scene image and flip status to ILLUSTRATED."""
    async with SessionLocal() as session:
        card = await session.get(WordFlashcard, card_id)
        if card is None:
            return
        card.status = "ILLUSTRATING"
        await session.commit()
        try:
            relative = await art_svc.illustrate(
                card.words or [],
                card.story_plan or {},
                card.user_id,
                card.id,
            )
        except Exception as exc:  # noqa: BLE001 — never break the request
            logger.warning("flashcard %s illustration failed: %s", card_id, exc)
            card.status = "FAILED"
            refunded = await _refund_quota_once(session, card)
            await session.commit()
            if refunded:
                logger.info("flashcard %s illustration failed; quota refunded", card_id)
            return
        card.image_key = relative[:255]
        card.status = "ILLUSTRATED"
        if (getattr(card, "rarity", None) or "N") == "SSR":
            card.rarity = "UR"
        await session.commit()


def _schedule_illustration(card_id: str) -> None:
    try:
        loop = asyncio.get_running_loop()
    except RuntimeError:
        return
    loop.create_task(_run_illustration(card_id))

@router.post("/pool", status_code=201)
async def add_candidate(
    payload: CandidateIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    lemma = " ".join(payload.lemma.split())[:80]
    if not lemma:
        raise HTTPException(422, "词条不能为空")
    # English lemmas are case-insensitive for dedupe; keep CJK as typed.
    if lemma.isascii():
        lemma = lemma.lower()
    module = payload.module if payload.module in _ALLOWED_MODULES else "vocab"
    day_key = _today()
    existing = await db.scalar(
        select(WordCandidate).where(
            WordCandidate.user_id == user.id,
            WordCandidate.lemma == lemma,
            WordCandidate.day_key == day_key,
        )
    )
    if existing is not None:
        if existing.card_id is None:
            # Refresh metadata from the module the learner came from.
            existing.pos = (payload.pos or existing.pos or "")[:24] or None
            existing.ipa = (payload.ipa or existing.ipa or "")[:120] or None
            existing.gloss = (payload.gloss or existing.gloss or "")[:200] or None
            existing.module = module
            await db.commit()
        return {"id": existing.id, "already": True, "card_id": existing.card_id or ""}
    row = WordCandidate(
        user_id=user.id,
        lemma=lemma,
        pos=(payload.pos or "")[:24] or None,
        ipa=(payload.ipa or "")[:120] or None,
        gloss=(payload.gloss or "")[:200] or None,
        module=module,
        ref_id=(payload.ref_id or "")[:64] or None,
        day_key=day_key,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"id": row.id, "already": False, "card_id": ""}


@router.get("/pool")
async def list_pool(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(120, ge=1, le=300),
) -> dict:
    rows = (
        await db.execute(
            select(WordCandidate)
            .where(WordCandidate.user_id == user.id, WordCandidate.card_id.is_(None))
            .order_by(WordCandidate.created_at.desc())
            .limit(limit)
        )
    ).scalars()
    return {
        "candidates": [
            {
                "id": r.id,
                "lemma": r.lemma,
                "pos": r.pos or "",
                "ipa": r.ipa or "",
                "gloss": r.gloss or "",
                "module": r.module,
                "day_key": r.day_key,
                "created_at": r.created_at.isoformat() if r.created_at else "",
            }
            for r in rows
        ]
    }


@router.delete("/pool/{candidate_id}")
async def remove_candidate(
    candidate_id: int,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    await db.execute(
        delete(WordCandidate).where(
            WordCandidate.id == candidate_id, WordCandidate.user_id == user.id
        )
    )
    await db.commit()
    return {"ok": True}


@router.get("/quota")
async def quota(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    row = await _quota(db, user.id)
    return _quota_out(row, _today())


@router.post("", status_code=201)
async def create_card(
    payload: CreateCardIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    day_key = (payload.day_key or _today())[:10]
    ids = list(dict.fromkeys(payload.pool_ids))
    if not 3 <= len(ids) <= 5:
        raise HTTPException(422, "一次需要选 3–5 个词")
    rows = (
        await db.execute(
            select(WordCandidate).where(
                WordCandidate.user_id == user.id,
                WordCandidate.id.in_(ids),
                WordCandidate.card_id.is_(None),
            )
        )
    ).scalars().all()
    if len(rows) != len(ids):
        raise HTTPException(409, "部分词已用于其他闪卡或已被移除，请刷新重选")
    if await _daily_created_count(db, user.id, day_key) >= _DAILY_SUCCESS_CAP:
        raise HTTPException(429, _DAILY_CAP_DETAIL)
    quota_row = await _quota(db, user.id)
    info = _quota_out(quota_row, day_key)
    if not settings.free_access_mode:
        if info["plan"] == "monthly":
            if info["month_left"] <= 0:
                raise HTTPException(402, "本月闪卡额度已用完")
        elif info["free_left"] <= 0:
            raise HTTPException(402, "免费闪卡次数已用完，可按张 ¥0.8 或包月 ¥9/30 张")
    ordered = sorted(
        rows, key=lambda r: r.created_at or datetime.now(timezone.utc)
    )
    words = [
        {
            "lemma": r.lemma,
            "pos": r.pos or "",
            "ipa": r.ipa or "",
            "gloss": r.gloss or "",
            "module": r.module or "vocab",
        }
        for r in ordered
    ]
    modules = [r.module or "vocab" for r in ordered]
    rarity = _rarity_for_words(words, modules)
    try:
        story = await story_svc.generate_story(words)
    except story_svc.StoryGenerationError as exc:
        raise HTTPException(502, f"故事生成失败：{exc}") from exc
    except RuntimeError as exc:
        raise HTTPException(503, "故事生成服务暂未开通") from exc
    charge = "monthly" if info["plan"] == "monthly" else "free"
    card = WordFlashcard(
        id=secrets.token_hex(16),
        user_id=user.id,
        day_key=day_key,
        words=words,
        story_zh=story["story_zh"],
        story_slots=story["slots"],
        story_plan=story["plan"],
        status="READY",
        rarity=rarity,
        quota_charge=charge,
    )
    db.add(card)
    if charge == "monthly":
        quota_row.month_used = info["month_used"] + 1
        quota_row.period_key = _month_key(day_key)
    else:
        quota_row.free_used += 1
    for row in rows:
        row.card_id = card.id
    await db.commit()
    await db.refresh(card)
    _schedule_illustration(card.id)
    return {"card": _card_out(card), "quota": _quota_out(quota_row, day_key)}


@router.get("")
async def list_cards(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    before: str | None = Query(None, max_length=10),
    limit: int = Query(20, ge=1, le=50),
) -> dict:
    stmt = select(WordFlashcard).where(WordFlashcard.user_id == user.id)
    if before:
        stmt = stmt.where(WordFlashcard.day_key < before)
    rows = (
        await db.execute(
            stmt.order_by(WordFlashcard.created_at.desc()).limit(limit)
        )
    ).scalars().all()
    best: dict[str, int] = {}
    translated: set[str] = set()
    if rows:
        ids = [r.id for r in rows]
        got = (
            await db.execute(
                select(WordFlashcardAttempt.card_id, WordFlashcardAttempt.score)
                .where(
                    WordFlashcardAttempt.user_id == user.id,
                    WordFlashcardAttempt.card_id.in_(ids),
                )
            )
        ).all()
        for card_id, score in got:
            translated.add(card_id)
            value = int(score or 0)
            prev = best.get(card_id)
            if prev is None or value > prev:
                best[card_id] = value
    cards = []
    for row in rows:
        item = _card_out(row)
        item["best_score"] = best.get(row.id, 0)
        item["translated"] = row.id in translated
        cards.append(item)
    return {"cards": cards, "next_before": rows[-1].day_key if rows else ""}


@router.get("/{card_id}")
async def get_card(
    card_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    row = await db.get(WordFlashcard, card_id)
    if row is None or row.user_id != user.id:
        raise HTTPException(404, "闪卡不存在")
    attempts = (
        await db.execute(
            select(WordFlashcardAttempt)
            .where(WordFlashcardAttempt.card_id == card_id)
            .order_by(WordFlashcardAttempt.created_at.desc())
            .limit(5)
        )
    ).scalars().all()
    return {
        "card": _card_out(row),
        "attempts": [
            {
                "score": a.score,
                "answer_en": a.answer_en,
                "coverage": a.coverage or {},
                "feedback": a.feedback or {},
                "created_at": a.created_at.isoformat() if a.created_at else "",
            }
            for a in attempts
        ],
    }


@router.post("/{card_id}/illustrate")
async def reillustrate(
    card_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    """Re-run illustration (free of charge: 额度只按成卡扣一次)."""
    row = await db.get(WordFlashcard, card_id)
    if row is None or row.user_id != user.id:
        raise HTTPException(404, "闪卡不存在")
    if row.status == "ILLUSTRATING":
        return {"ok": True, "status": row.status}
    row.status = "READY"
    await db.commit()
    _schedule_illustration(row.id)
    return {"ok": True, "status": "ILLUSTRATING"}


@router.post("/{card_id}/attempt")
async def submit_attempt(
    card_id: str,
    payload: AttemptIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    row = await db.get(WordFlashcard, card_id)
    if row is None or row.user_id != user.id:
        raise HTTPException(404, "闪卡不存在")
    answer = payload.answer_en.strip()
    if len(answer) < 8 or " " not in answer:
        raise HTTPException(422, "先写一句英文再来批改")
    result = await story_svc.grade_answer(row.story_zh, row.words or [], answer)
    attempt = WordFlashcardAttempt(
        card_id=card_id,
        user_id=user.id,
        answer_en=answer[:2000],
        coverage=result["coverage"],
        feedback=result["feedback"],
        score=result["score"],
    )
    db.add(attempt)
    await db.commit()
    return result
