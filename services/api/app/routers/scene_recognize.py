"""Scene photo recognize: cloud VL refine for on-device seed labels."""

from __future__ import annotations

import base64
import hashlib
import re
from datetime import datetime, timedelta, timezone
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy.dialects.postgresql import insert as postgres_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.deps import get_current_user
from app.models import ScenePhotoQuota, User
from app.services.scene_vl import refine_scene_labels
from app.services import corpus_retrieval
from app.services.user_assets import list_active_entitlements

router = APIRouter(prefix="/learning", tags=["learning"])
_DAILY_FREE_LIMIT = 3
_QUOTA_TIMEZONE = timezone(timedelta(hours=8))

_DATA_URL_RE = re.compile(
    r"^data:(image/(?:jpeg|jpg|png|webp));base64,([A-Za-z0-9+/=\s]+)$",
    re.IGNORECASE,
)


class SceneSeedLabelIn(BaseModel):
    word: str = Field(default="", max_length=48)
    chinese: str = Field(default="", max_length=32)
    confidence: float = Field(default=0.5, ge=0, le=1)
    anchor_x: float = Field(default=0.5, ge=0, le=1)
    anchor_y: float = Field(default=0.42, ge=0, le=1)


class SceneRecognizeIn(BaseModel):
    image_base64: str = Field(min_length=32, max_length=2_500_000)
    mime: str = Field(default="image/jpeg", max_length=32)
    seed_labels: list[SceneSeedLabelIn] = Field(default_factory=list)
    scene: str = Field(default="", max_length=32)
    limit: int = Field(default=8, ge=1, le=12)


class SceneLabelOut(BaseModel):
    word: str
    chinese: str = ""
    confidence: float = 0.8
    anchor_x: float = 0.5
    anchor_y: float = 0.42
    source: str = "cloud"
    scene: str = ""
    corpus: dict[str, Any] | None = None


class SceneRecognizeOut(BaseModel):
    labels: list[SceneLabelOut]
    model: str
    refined: bool = True


def _decode_image(payload: SceneRecognizeIn) -> tuple[str, str]:
    raw = (payload.image_base64 or "").strip()
    mime = (payload.mime or "image/jpeg").strip().lower() or "image/jpeg"
    match = _DATA_URL_RE.match(raw)
    if match:
        mime = match.group(1).lower()
        if mime == "image/jpg":
            mime = "image/jpeg"
        raw = match.group(2)
    raw = re.sub(r"\s+", "", raw)
    try:
        data = base64.b64decode(raw, validate=False)
    except Exception as exc:
        raise HTTPException(400, "invalid image_base64") from exc
    if len(data) < 64:
        raise HTTPException(400, "image too small")
    if len(data) > 1_800_000:
        raise HTTPException(400, "image too large; compress under ~1.3MB")
    # Re-encode to strip whitespace / data-url framing for the VL client.
    return base64.b64encode(data).decode("ascii"), mime


async def _reserve_photo_quota(db: AsyncSession, user_id: int, image_hash: str) -> None:
    if settings.free_access_mode:
        await db.commit()
        return
    entitlements = await list_active_entitlements(db, user_id)
    if any(row.asset_kind == "membership" and row.asset_ref == "pro" for row in entitlements):
        await db.commit()
        return

    day = datetime.now(_QUOTA_TIMEZONE).date()
    insert = sqlite_insert if db.get_bind().dialect.name == "sqlite" else postgres_insert
    # The write acquires SQLite's writer lock. PostgreSQL locks the daily row
    # before reading its hashes, including when two requests create it at once.
    await db.execute(
        insert(ScenePhotoQuota)
        .values(user_id=user_id, day=day, image_hashes=[])
        .on_conflict_do_nothing(index_elements=["user_id", "day"])
    )
    row = await db.get(ScenePhotoQuota, (user_id, day), with_for_update=True)
    assert row is not None
    if image_hash not in row.image_hashes:
        if len(row.image_hashes) >= _DAILY_FREE_LIMIT:
            await db.rollback()
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="scene_photo_daily_quota_exhausted",
            )
        row.image_hashes = [*row.image_hashes, image_hash]
    # Release the lock before calling the external service. A retry with the
    # same image is covered by this reservation even if the upstream fails.
    await db.commit()


@router.post("/scene-recognize", response_model=SceneRecognizeOut)
async def scene_recognize(
    payload: SceneRecognizeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> SceneRecognizeOut:
    if not (settings.dashscope_api_key or "").strip():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="云端识物未配置（缺少 DashScope key）",
        )
    image_b64, mime = _decode_image(payload)
    image_hash = hashlib.sha256(image_b64.encode("ascii")).hexdigest()
    await _reserve_photo_quota(db, user.id, image_hash)
    seeds: list[dict[str, Any]] = [
        item.model_dump() for item in payload.seed_labels[:12]
    ]
    try:
        items = await refine_scene_labels(
            image_base64=image_b64,
            mime=mime,
            seed_labels=seeds,
            limit=payload.limit,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"云端识物失败：{exc}",
        ) from exc
    model = (settings.scene_vl_model or "qwen3-vl-plus").strip() or "qwen3-vl-plus"
    # 整图场景：前端显式传入优先；否则取 VL 标签里首个非空粗场景。
    scene = payload.scene.strip()
    if not scene:
        for row in items:
            scene = str(row.get("scene") or "").strip()
            if scene:
                break
    labels: list[SceneLabelOut] = []
    for row in items:
        word = str(row["word"]).strip()
        corpus_pack = corpus_retrieval.retrieve({
            'material_type': 'photo',
            'bind_object': word,
            'scene': scene,
            'source_ref': {'kind': 'photo', 'pointer': image_hash[:12]},
        })
        labels.append(
            SceneLabelOut(
                word=word,
                chinese=str(row.get("chinese") or ""),
                confidence=float(row.get("confidence") or 0.8),
                anchor_x=float(row.get("anchor_x") or 0.5),
                anchor_y=float(row.get("anchor_y") or 0.42),
                source="cloud",
                scene=str(row.get("scene") or scene or ""),
                corpus=corpus_retrieval.compact_pack(corpus_pack)
                if corpus_pack.get('matched')
                else None,
            )
        )
    return SceneRecognizeOut(
        labels=labels,
        model=model,
        refined=True,
    )
