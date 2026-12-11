"""拍照识物伴学：按素材源返回实物对应的英文句子。

链路：App 拍照 → /learning/scene-recognize 拿词 → 这个接口按词取句子
（先查语料库，落空再让大模型按同一套提示词生成）→ TTS + 数字人表情。
"""

from __future__ import annotations

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services.photo_coach import compose_photo_items, options

router = APIRouter(prefix="/learning", tags=["learning"])


class PhotoCoachIn(BaseModel):
    words: list[str] = Field(default_factory=list, max_length=12)
    source: str = Field(default="bbc", max_length=24)
    level: str = Field(default="初中", max_length=12)
    limit: int = Field(default=4, ge=1, le=6)
    allow_cross_source: bool = True
    allow_llm: bool = True


class PhotoCoachItemOut(BaseModel):
    word: str
    en: str
    zh: str = ""
    ask: str = ""
    emotion: str = "平静"
    origin: str = "corpus"
    source: str = ""
    level: str = ""
    item_id: str = ""
    match: str = ""
    media: str = ""
    start: float = 0.0
    quality_status: str = ""


class PhotoCoachOut(BaseModel):
    source: str
    source_label: str
    level: str
    words: list[str] = Field(default_factory=list)
    items: list[PhotoCoachItemOut] = Field(default_factory=list)
    generated: list[str] = Field(default_factory=list)
    missing: list[str] = Field(default_factory=list)


class PhotoCoachOptionsOut(BaseModel):
    app_name: str
    version: str
    default_source: str
    default_level: str
    sources: list[dict]
    levels: list[dict]
    emotions: list[str]
    corpus: dict


@router.get("/photo-coach/options", response_model=PhotoCoachOptionsOut)
async def photo_coach_options(user: User = Depends(get_current_user)) -> PhotoCoachOptionsOut:
    _ = user
    return PhotoCoachOptionsOut(**options())


@router.post("/photo-coach", response_model=PhotoCoachOut)
async def photo_coach(
    payload: PhotoCoachIn,
    user: User = Depends(get_current_user),
) -> PhotoCoachOut:
    _ = user
    result = await compose_photo_items(
        words=payload.words,
        source=payload.source,
        level=payload.level,
        limit=payload.limit,
        allow_cross_source=payload.allow_cross_source,
        allow_llm=payload.allow_llm,
    )
    return PhotoCoachOut(
        source=str(result["source"]),
        source_label=str(result["source_label"]),
        level=str(result["level"]),
        words=list(result["words"]),
        items=[PhotoCoachItemOut(**row) for row in result["items"]],
        generated=list(result["generated"]),
        missing=list(result["missing"]),
    )
