"""Word -> phoneme demo hints for digital-human phoneme cards.

静态词典查询，无用户数据、无副作用，因此不要求登录：单词详情、精讲层
在未登录状态下也要能给出口型提示。
"""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user_optional
from app.models import LearnEvent, User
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


MAX_EVENTS = 100


class HintEventIn(BaseModel):
    """一次曝光或点击。字段与 App 端 `PhonemeHintEvent.toJson()` 对齐。"""

    kind: str = Field(default="exposure", pattern="^(exposure|tap)$")
    word: str = Field(..., min_length=1, max_length=64)
    phonemes: list[str] = Field(default_factory=list, max_length=8)
    source: str = Field(default="rule", max_length=16)
    char: str = Field(default="", max_length=32)
    surface: str = Field(default="", max_length=32)
    tapped: str | None = Field(default=None, max_length=16)
    at: str | None = Field(default=None, max_length=40)


class HintEventsIn(BaseModel):
    events: list[HintEventIn] = Field(..., min_length=1, max_length=MAX_EVENTS)


@router.post("/hints/events")
async def hint_events(
    payload: HintEventsIn,
    user: User | None = Depends(get_current_user_optional),
    db: AsyncSession = Depends(get_db),
) -> dict[str, int | str]:
    """批量写入音素提示埋点。

    落 `learn_events`（module=`digital_human`），复用现成的按用户/时间索引，
    不新建表。匿名请求直接跳过——埋点要按用户看效果，没有 user_id 的行
    只会污染表，所以不落库也不报错，避免 App 端要处理 401。
    """
    if user is None:
        return {"accepted": 0, "skipped": len(payload.events), "reason": "anonymous"}

    now = datetime.now(timezone.utc)
    for event in payload.events:
        db.add(
            LearnEvent(
                event_id=f"ph_{uuid.uuid4().hex[:20]}",
                user_id=int(user.id),
                module="digital_human",
                event_type=f"phoneme_hint_{event.kind}",
                payload_json=json.dumps(
                    {
                        "word": event.word,
                        "phonemes": event.phonemes,
                        "source": event.source,
                        "char": event.char,
                        "surface": event.surface,
                        "tapped": event.tapped,
                        "at": event.at,
                    },
                    ensure_ascii=False,
                ),
                created_at=now,
            )
        )
    await db.commit()
    return {"accepted": len(payload.events), "skipped": 0}


@router.get("/hints/{word}", response_model=HintsOut)
def one_word_hints(word: str) -> HintsOut:
    hints, missing = phoneme_hints.hints_for_words([word])
    return HintsOut(hints=hints, missing=missing, version=phoneme_hints.VERSION)
