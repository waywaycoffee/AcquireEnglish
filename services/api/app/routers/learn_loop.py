"""Learn-loop API: events, levels, goals, tutor sessions, today completion."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import learn_loop as loop
from app.services.commerce.quotas import QuotaExhausted, consume_quota

router = APIRouter(prefix="/learn-loop", tags=["learn-loop"])


class LearnEventIn(BaseModel):
    event_id: str | None = Field(default=None, max_length=64)
    module: str = Field(default="misc", min_length=1, max_length=32)
    event_type: str = Field(..., min_length=1, max_length=64)
    payload: dict[str, Any] | None = None


class GoalIn(BaseModel):
    goal_code: str = Field(..., min_length=1, max_length=32)
    confirmed: bool = True
    stage: str = Field(default="", max_length=32)
    grade: str = Field(default="", max_length=32)
    suggested_goal_code: str | None = Field(default=None, max_length=32)
    locked_by_parent: bool = False


class TutorStartIn(BaseModel):
    material_id: str = Field(default="", max_length=120)
    intent: str = Field(default="general", max_length=64)
    meta: dict[str, Any] | None = None


class TutorTouchIn(BaseModel):
    turns_delta: int = Field(default=1, ge=0, le=20)
    meta_patch: dict[str, Any] | None = None


class QuizItemIn(BaseModel):
    item_id: str | None = Field(default=None, max_length=64)
    source_material_id: str = Field(default="", max_length=120)
    item_type: str = Field(default="mcq", max_length=32)
    stem: str = Field(default="", max_length=4000)
    answer: str = Field(default="", max_length=2000)
    level: str = Field(default="", max_length=16)
    payload: dict[str, Any] | None = None


@router.post("/events")
async def post_event(
    body: LearnEventIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    return await loop.ingest_event(
        db,
        user_id=int(user.id),
        module=body.module,
        event_type=body.event_type,
        payload=body.payload,
        event_id=body.event_id,
    )


@router.get("/levels")
async def get_levels(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    return await loop.get_levels(db, int(user.id))


@router.get("/goals/catalog")
async def goals_catalog(
    _user: User = Depends(get_current_user),
) -> dict[str, Any]:
    return {"items": loop.goal_catalog()}


@router.get("/goals/me")
async def get_my_goal(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    goal = await loop.get_goal(db, int(user.id))
    return goal or {
        "goal_code": "",
        "confirmed": False,
        "suggested_goal_code": "",
        "targets": {},
    }


@router.put("/goals/me")
async def put_my_goal(
    body: GoalIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        return await loop.set_goal(
            db,
            user_id=int(user.id),
            goal_code=body.goal_code,
            confirmed=body.confirmed,
            stage=body.stage,
            grade=body.grade,
            suggested_goal_code=body.suggested_goal_code,
            locked_by_parent=body.locked_by_parent,
        )
    except ValueError as exc:
        raise HTTPException(400, str(exc)) from exc
    except PermissionError as exc:
        raise HTTPException(403, "目标已被家长锁定，无法修改") from exc


@router.post("/tutor/sessions")
async def start_tutor(
    body: TutorStartIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        await consume_quota(
            db,
            int(user.id),
            "tutor_session",
            module_code="digital_human",
        )
    except QuotaExhausted as exc:
        raise HTTPException(
            status_code=402,
            detail={
                "code": "quota_exhausted",
                "message": "评测服务暂未开通或今日次数已用完，请稍后重试",
                "quota": exc.status,
            },
        ) from exc
    return await loop.start_tutor_session(
        db,
        user_id=int(user.id),
        material_id=body.material_id,
        intent=body.intent,
        meta=body.meta,
    )


@router.post("/tutor/sessions/{session_id}/touch")
async def touch_tutor(
    session_id: str,
    body: TutorTouchIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        return await loop.touch_tutor_session(
            db,
            user_id=int(user.id),
            session_id=session_id,
            turns_delta=body.turns_delta,
            meta_patch=body.meta_patch,
        )
    except KeyError as exc:
        raise HTTPException(404, "导师会话不存在") from exc


@router.post("/quiz-items")
async def post_quiz_item(
    body: QuizItemIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    saved = await loop.save_quiz_item(
        db,
        user_id=int(user.id),
        source_material_id=body.source_material_id,
        item_type=body.item_type,
        stem=body.stem,
        answer=body.answer,
        level=body.level,
        payload=body.payload,
        item_id=body.item_id,
    )
    await loop.ingest_event(
        db,
        user_id=int(user.id),
        module="tutor",
        event_type="tutor_quiz_generated",
        payload={
            "item_id": saved["item_id"],
            "material_id": body.source_material_id,
            "item_type": body.item_type,
        },
        event_id=f"quiz_{saved['item_id']}",
    )
    return saved


@router.get("/today")
async def today(
    day: str | None = None,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    return await loop.today_completion(db, int(user.id), day=day)
