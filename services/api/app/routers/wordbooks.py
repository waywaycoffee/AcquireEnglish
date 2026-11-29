"""Authenticated helpers for custom AcquireEnglish word books."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services.aewb_vocab import build_vocab

router = APIRouter(prefix="/wordbooks", tags=["wordbooks"])


class VocabFromTextBody(BaseModel):
    text: str = Field(min_length=1, max_length=24000)
    title: str = Field(default="", max_length=80)
    limit: int = Field(default=400, ge=10, le=400)


@router.post("/vocab-from-text")
async def vocab_from_text(
    body: VocabFromTextBody,
    user: User = Depends(get_current_user),
) -> dict:
    _ = user.id
    try:
        return await build_vocab(text=body.text, title=body.title, limit=body.limit)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc
