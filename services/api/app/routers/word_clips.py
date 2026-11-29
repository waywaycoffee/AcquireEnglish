"""Word-card film/teaching clip search (PRD 单词卡影视语境片段)."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user, get_current_user_optional
from app.models import User
from app.services import learn_loop as loop
from app.services import word_clip_store

router = APIRouter(prefix="/words/clips", tags=["words-clips"])


class ClipViewBody(BaseModel):
    word: str = Field(min_length=1, max_length=80)
    video_id: str = Field(min_length=1, max_length=120)
    clip_start: float = 0
    clip_end: float = 0
    is_complete: bool = False


@router.get("/search")
async def search_word_clip(
    word: str = Query(..., min_length=1, max_length=80),
    level: str = Query(default="初中", max_length=40),
    limit: int = Query(default=1, ge=1, le=3),
    user: User | None = Depends(get_current_user_optional),
) -> dict[str, Any]:
    """Return one best cleared clip for the word (limit reserved for later)."""
    _ = limit  # phase-1 fixed single hit
    result = word_clip_store.search_clip(
        word=word,
        level=level,
        user_id=int(user.id) if user is not None else None,
    )
    return result


@router.post("/view")
async def record_word_clip_view(
    body: ClipViewBody,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    """Record play completion; first complete → FSRS + learn_events (strategy A)."""
    result = word_clip_store.record_view(
        user_id=int(user.id),
        word=body.word,
        video_id=body.video_id,
        clip_start=body.clip_start,
        clip_end=body.clip_end,
        is_complete=body.is_complete,
    )
    # First FSRS-eligible view → ingest learn_events (deduped by stable event_id).
    if result.get("is_first_fsrs"):
        lemma = str(result.get("word") or body.word).strip().lower()
        video_id = str(result.get("video_id") or body.video_id).strip()
        event = await loop.ingest_event(
            db,
            user_id=int(user.id),
            module="words",
            event_type="video_context_study",
            payload={
                "lemma": lemma,
                "word": lemma,
                "video_id": video_id,
                "clip_start": float(body.clip_start),
                "clip_end": float(body.clip_end),
                "trigger_type": "video_context_study",
            },
            event_id=f"wcs:{int(user.id)}:{lemma}:{video_id}",
        )
        result["learn_event"] = {
            "event_id": event.get("event_id"),
            "deduped": event.get("deduped"),
            "fsrs_hint": event.get("fsrs_hint"),
        }
    return result
