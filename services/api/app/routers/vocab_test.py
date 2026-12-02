"""Yes/No receptive vocabulary test API (PRD vocabtest / V_YesNo)."""

from __future__ import annotations

import json
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user, get_current_user_optional
from app.models import User, VocabItem, VocabTestRecord
from app.services import vocab_yesno as vy

router = APIRouter(prefix="/vocab-test", tags=["vocab-test"])


class StartIn(BaseModel):
    test_type: str = Field(default="standard", pattern=r"^(standard|quick)$")


class StartOut(BaseModel):
    test_id: str
    test_type: str
    items: list[dict]
    n_real: int
    n_pseudo: int
    pool_size: int = vy.POOL_SIZE


class SubmitIn(BaseModel):
    test_id: str = Field(min_length=8, max_length=64)
    test_type: str = Field(default="standard", pattern=r"^(standard|quick)$")
    answers: dict[str, str]
    # Client echo for multi-worker / cold restart resilience.
    items: list[dict] | None = None


class HistoryOut(BaseModel):
    items: list[dict]


def _normalize_answers(raw: dict[str, str]) -> dict[str, str]:
    out: dict[str, str] = {}
    for key, value in raw.items():
        word = str(key).strip().lower()
        ans = str(value).strip().lower()
        if not word:
            continue
        if ans in {"yes", "y", "1", "true", "认识"}:
            out[word] = "yes"
        elif ans in {"no", "n", "0", "false", "不认识"}:
            out[word] = "no"
        else:
            raise HTTPException(400, f"invalid answer for {word}")
    return out


async def _enforce_cooldown(
    *, db: AsyncSession, user: User, test_type: str
) -> None:
    spec = vy.TEST_SPECS[test_type]
    cooldown = spec["cooldown"]
    result = await db.execute(
        select(VocabTestRecord)
        .where(
            VocabTestRecord.user_id == user.id,
            VocabTestRecord.test_type == test_type,
        )
        .order_by(VocabTestRecord.created_at.desc())
        .limit(1)
    )
    last = result.scalar_one_or_none()
    if last is None:
        return
    created = last.created_at
    if created.tzinfo is None:
        created = created.replace(tzinfo=timezone.utc)
    elapsed = datetime.now(timezone.utc) - created
    if elapsed < cooldown:
        minutes = max(1, int((cooldown - elapsed).total_seconds() // 60))
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            detail=f"请 {minutes} 分钟后再测（{test_type}）",
        )


async def _enqueue_unknown_vocab(
    *, db: AsyncSession, user: User, words: list[str]
) -> int:
    """Seed cloud vocab rows for unknown real words (FSRS-ready stubs)."""
    added = 0
    for word in words:
        lemma = word.strip().lower()
        if not lemma:
            continue
        existing = await db.execute(
            select(VocabItem).where(
                VocabItem.user_id == user.id,
                VocabItem.word == lemma,
                VocabItem.lesson_id == "vocab_yesno",
            )
        )
        item = existing.scalar_one_or_none()
        if item is None:
            db.add(
                VocabItem(
                    user_id=user.id,
                    word=lemma,
                    context="vocab_yesno",
                    course_id="vocab_test",
                    lesson_id="vocab_yesno",
                    mastery="new",
                    ease=2.5,
                    interval_days=0,
                    repetitions=0,
                    due_at=datetime.now(timezone.utc),
                )
            )
            added += 1
        # Existing cards: leave scheduling intact (observation only).
    return added


@router.post("/start", response_model=StartOut)
async def start_test(
    payload: StartIn,
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> StartOut:
    test_type = payload.test_type
    if user is not None:
        await _enforce_cooldown(db=db, user=user, test_type=test_type)
    test_id, items = vy.build_test_items(test_type=test_type)
    public = [it.to_public() for it in items]
    n_real = sum(1 for it in items if it.is_real)
    n_pseudo = len(items) - n_real
    return StartOut(
        test_id=test_id,
        test_type=test_type,
        items=public,
        n_real=n_real,
        n_pseudo=n_pseudo,
    )


@router.post("/submit")
async def submit_test(
    payload: SubmitIn,
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> dict:
    answers = _normalize_answers(payload.answers)
    session = vy.get_session(payload.test_id)
    items: list[dict]
    if session is not None:
        items = list(session.get("items") or [])
        test_type = str(session.get("test_type") or payload.test_type)
    elif payload.items:
        items = list(payload.items)
        test_type = payload.test_type
    else:
        raise HTTPException(404, "test session expired; restart the test")

    # Idempotent: same test_id already saved.
    if user is not None:
        existing = await db.execute(
            select(VocabTestRecord).where(VocabTestRecord.test_id == payload.test_id)
        )
        prior = existing.scalar_one_or_none()
        if prior is not None:
            return {
                "estimate": int(prior.estimate),
                "ci_low": int(prior.ci_low),
                "ci_high": int(prior.ci_high),
                "pf": prior.pf,
                "ph": prior.ph,
                "p_true": prior.p_true,
                "layer_stats": json.loads(prior.layer_stats or "{}"),
                "unknown_words": json.loads(prior.unknown_words or "[]"),
                "known_words": [],
                "cefr": prior.cefr,
                "exam_label": vy.exam_label_for_cefr(prior.cefr),
                "reliability": prior.reliability,
                "pool_size": prior.pool_size,
                "hit_count": prior.hit_count,
                "false_alarm_count": prior.false_alarm_count,
                "n_real": prior.n_real,
                "n_pseudo": prior.n_pseudo,
                "idempotent": True,
            }

    # Validate answers cover every item.
    expected = {str(it.get("word") or "").strip().lower() for it in items}
    expected.discard("")
    missing = expected - set(answers)
    if missing:
        raise HTTPException(400, f"missing answers: {len(missing)}")
    extra = set(answers) - expected
    if extra:
        raise HTTPException(400, f"unexpected answers: {len(extra)}")

    scored = vy.score_yesno(items=items, answers=answers)
    real_words = [
        str(it.get("word") or "").strip().lower()
        for it in items
        if it.get("is_real")
    ]
    pseudo_words = [
        str(it.get("word") or "").strip().lower()
        for it in items
        if not it.get("is_real")
    ]

    if user is not None:
        await _enforce_cooldown(db=db, user=user, test_type=test_type)
        queued = await _enqueue_unknown_vocab(
            db=db, user=user, words=list(scored["unknown_words"])
        )
        record = VocabTestRecord(
            user_id=user.id,
            test_id=payload.test_id,
            test_type=test_type,
            hit_count=int(scored["hit_count"]),
            false_alarm_count=int(scored["false_alarm_count"]),
            n_real=int(scored["n_real"]),
            n_pseudo=int(scored["n_pseudo"]),
            pool_size=int(scored["pool_size"]),
            estimate=float(scored["estimate"]),
            ci_low=float(scored["ci_low"]),
            ci_high=float(scored["ci_high"]),
            p_true=float(scored["p_true"]),
            ph=float(scored["ph"]),
            pf=float(scored["pf"]),
            real_words=json.dumps(real_words, ensure_ascii=False),
            pseudo_words=json.dumps(pseudo_words, ensure_ascii=False),
            answers=json.dumps(answers, ensure_ascii=False),
            layer_stats=json.dumps(scored["layer_stats"], ensure_ascii=False),
            unknown_words=json.dumps(scored["unknown_words"], ensure_ascii=False),
            cefr=str(scored["cefr"]),
            reliability=str(scored["reliability"]),
        )
        db.add(record)
        await db.commit()
        scored["queued_review"] = queued
    else:
        scored["queued_review"] = 0

    vy.pop_session(payload.test_id)
    scored["test_id"] = payload.test_id
    scored["test_type"] = test_type
    scored["idempotent"] = False
    return scored


@router.get("/history", response_model=HistoryOut)
async def history(
    limit: int = Query(default=20, ge=1, le=100),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> HistoryOut:
    result = await db.execute(
        select(VocabTestRecord)
        .where(VocabTestRecord.user_id == user.id)
        .order_by(VocabTestRecord.created_at.desc())
        .limit(limit)
    )
    rows = result.scalars().all()
    items = [
        {
            "test_id": row.test_id,
            "test_type": row.test_type,
            "created_at": row.created_at.isoformat() if row.created_at else None,
            "estimate": int(row.estimate),
            "ci_low": int(row.ci_low),
            "ci_high": int(row.ci_high),
            "pf": row.pf,
            "cefr": row.cefr,
            "reliability": row.reliability,
            "layer_stats": json.loads(row.layer_stats or "{}"),
        }
        for row in rows
    ]
    return HistoryOut(items=items)
