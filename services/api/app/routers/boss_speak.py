"""塔防 Boss 中译英判题接口。

客户端只上传题面与孩子的作答，判题密钥全在服务端；判定失败返回降级结果，
不让战斗卡住。
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services import boss_speak

router = APIRouter(prefix="/boss-speak", tags=["boss-speak"])


class GradeIn(BaseModel):
    prompt_zh: str = Field(..., min_length=1, max_length=600)
    model_sentence: str = Field(..., min_length=1, max_length=400)
    spoken_text: str = Field(default="", max_length=600)
    target_word: str = Field(default="", max_length=80)
    attempt: int = Field(default=1, ge=1, le=5)


@router.post("/judge")
async def judge(
    payload: GradeIn,
    _user: User = Depends(get_current_user),
) -> dict[str, Any]:
    return await boss_speak.grade_answer(
        prompt_zh=payload.prompt_zh,
        model_sentence=payload.model_sentence,
        target_word=payload.target_word,
        spoken_text=payload.spoken_text,
        attempt=payload.attempt,
    )
