"""Word -> phoneme demo hints for digital-human phoneme cards.

静态词典查询，无用户数据、无副作用，因此不要求登录：单词详情、精讲层
在未登录状态下也要能给出口型提示。
"""

from __future__ import annotations

from fastapi import APIRouter
from pydantic import BaseModel, Field

from app.services import phoneme_hints

router = APIRouter(prefix="/phoneme", tags=["phoneme"])

MAX_WORDS = 200


class HintsIn(BaseModel):
    words: list[str] = Field(..., min_length=1, max_length=MAX_WORDS)


class HintsOut(BaseModel):
    """hints: 归一化后的词 -> 1~2 个示范音；missing: 词典里查不到的词（原样返回）。"""

    hints: dict[str, list[str]]
    missing: list[str]
    version: str


@router.post("/hints", response_model=HintsOut)
def word_hints(payload: HintsIn) -> HintsOut:
    hints, missing = phoneme_hints.hints_for_words(payload.words)
    return HintsOut(hints=hints, missing=missing, version=phoneme_hints.VERSION)


@router.get("/hints/{word}", response_model=HintsOut)
def one_word_hints(word: str) -> HintsOut:
    hints, missing = phoneme_hints.hints_for_words([word])
    return HintsOut(hints=hints, missing=missing, version=phoneme_hints.VERSION)
