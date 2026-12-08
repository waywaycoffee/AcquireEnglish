"""受控伴读闭环接口（块级问答 + 双维判定 + 规范句跟读）。

与自由话题对练 ``/learn-loop/tutor/ask`` 并存：本路由锚定阅读块，走结构化
判定与跟读收口；不要求 App 侧持有任何 vendor 密钥。
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import learn_loop, reading_companion as rc
from app.services import tutor_persona

router = APIRouter(prefix="/reading/companion", tags=["reading-companion"])


class StartIn(BaseModel):
    material_type: str = Field(default="reading", max_length=40)
    material_id: str = Field(..., min_length=1, max_length=120)
    current_chunk: str = Field(default="", max_length=80)
    meta: dict[str, Any] | None = None


class QuestionIn(BaseModel):
    session_id: str = Field(..., min_length=8, max_length=64)
    chunk_text: str = Field(default="", max_length=4000)
    chunk_ref: str = Field(default="", max_length=80)
    reference_points: list[str] | None = None
    level: str = Field(default="", max_length=20)
    question_level: str = Field(default="L1", max_length=8)
    bind_object: str = Field(default="", max_length=80)
    scene: str = Field(default="", max_length=40)
    atoms: list[str] | None = None


class TurnIn(BaseModel):
    session_id: str = Field(..., min_length=8, max_length=64)
    prompt_text: str = Field(..., min_length=1, max_length=500)
    spoken_text: str = Field(..., min_length=1, max_length=2000)
    chunk_ref: str = Field(default="", max_length=80)
    chunk_text: str = Field(default="", max_length=4000)
    reference_points: list[str] | None = None
    level: str = Field(default="", max_length=20)
    bind_object: str = Field(default="", max_length=80)
    scene: str = Field(default="", max_length=40)
    atoms: list[str] | None = None


class ReadbackIn(BaseModel):
    score: int = Field(..., ge=0, le=100)


class FinishBlockIn(BaseModel):
    session_id: str = Field(..., min_length=8, max_length=64)
    next_chunk: str = Field(default="", max_length=80)


@router.post("/sessions")
async def start_session(
    body: StartIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    material_type = tutor_persona.normalize_material_type(body.material_type) or "reading"
    session = await rc.start_session(
        db,
        user_id=int(user.id),
        material_type=material_type,
        material_id=body.material_id.strip(),
        current_chunk=body.current_chunk.strip(),
        meta=body.meta,
    )
    await learn_loop.ingest_event(
        db,
        user_id=int(user.id),
        module="reading_companion",
        event_type="companion_session_start",
        payload={
            "session_id": session.session_id,
            "material_type": session.material_type,
            "material_id": session.material_id,
        },
        event_id=f"cmp_start_{session.session_id}",
    )
    return {
        "session_id": session.session_id,
        "material_type": session.material_type,
        "material_id": session.material_id,
        "current_chunk": session.current_chunk,
        "block_state": session.block_state,
        "passed_count": session.passed_count,
        "reteach_count": session.reteach_count,
    }


@router.get("/state")
async def get_state(
    session_id: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    state = await rc.get_state(db, user_id=int(user.id), session_id=session_id)
    if state is None:
        raise HTTPException(404, "伴读会话不存在")
    return state


@router.post("/turn/question")
async def prepare_question(
    body: QuestionIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        return await rc.prepare_question(
            db,
            user_id=int(user.id),
            session_id=body.session_id,
            chunk_text=body.chunk_text.strip(),
            chunk_ref=body.chunk_ref.strip(),
            reference_points=body.reference_points,
            level=body.level.strip(),
            question_level=body.question_level.strip() or "L1",
            bind_object=body.bind_object.strip(),
            scene=body.scene.strip(),
            atoms=body.atoms,
        )
    except KeyError as exc:
        raise HTTPException(404, "伴读会话不存在") from exc


@router.post("/turn")
async def submit_turn(
    body: TurnIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        result = await rc.submit_answer(
            db,
            user_id=int(user.id),
            session_id=body.session_id,
            prompt_text=body.prompt_text.strip(),
            spoken_text=body.spoken_text.strip(),
            chunk_ref=body.chunk_ref.strip(),
            chunk_text=body.chunk_text.strip(),
            reference_points=body.reference_points,
            level=body.level.strip(),
            bind_object=body.bind_object.strip(),
            scene=body.scene.strip(),
            atoms=body.atoms,
        )
    except KeyError as exc:
        raise HTTPException(404, "伴读会话不存在") from exc

    if result.get("turn"):
        await learn_loop.ingest_event(
            db,
            user_id=int(user.id),
            module="reading_companion",
            event_type="companion_turn",
            payload={
                "session_id": body.session_id,
                "turn_id": result["turn"]["turn_id"],
                "meaning_status": result["turn"]["meaning_status"],
                "form_status": result["turn"]["form_status"],
                "outcome": result["turn"]["outcome"],
                "error_tags": result["turn"]["error_tags"],
            },
            event_id=f"cmp_turn_{result['turn']['turn_id']}",
        )
    return result


@router.post("/turns/{turn_id}/readback")
async def submit_readback(
    turn_id: str,
    body: ReadbackIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        result = await rc.submit_readback(
            db,
            user_id=int(user.id),
            turn_id=turn_id,
            score=body.score,
        )
    except KeyError as exc:
        raise HTTPException(404, "伴读轮次不存在") from exc

    await learn_loop.ingest_event(
        db,
        user_id=int(user.id),
        module="reading_companion",
        event_type="companion_readback",
        payload={
            "turn_id": turn_id,
            "score": body.score,
            "passed": result["passed"],
            "attempts": result["readback_attempts"],
        },
        event_id=f"cmp_readback_{turn_id}",
    )
    return result


@router.post("/block/finish")
async def finish_block(
    body: FinishBlockIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    try:
        result = await rc.finish_block(
            db,
            user_id=int(user.id),
            session_id=body.session_id,
            next_chunk=body.next_chunk.strip(),
        )
    except KeyError as exc:
        raise HTTPException(404, "伴读会话不存在") from exc

    await learn_loop.ingest_event(
        db,
        user_id=int(user.id),
        module="reading_companion",
        event_type="companion_block_finish",
        payload=result,
        event_id=f"cmp_finish_{body.session_id}",
    )
    return result
