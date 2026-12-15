"""Digital-human guided lessons (PRD: 唤起式讲解，素材锚定)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import basic_lesson_store
from app.services import digital_human_scripts as dh
from app.services import learn_loop as loop
from app.services.commerce.quotas import QuotaExhausted, consume_quota

router = APIRouter(prefix="/digital-human", tags=["digital-human"])


def _check_basic_lesson_owner(script_id: str, user_id: int) -> None:
    if not script_id.startswith("basic_"):
        return
    row = basic_lesson_store.get_lesson(script_id)
    if row is None or int(row.get("user_id") or 0) not in {0, user_id}:
        raise HTTPException(404, "讲解脚本不存在或未发布")


class AnchorIn(BaseModel):
    material_type: str = Field(..., min_length=1, max_length=40)
    material_id: str = Field(..., min_length=1, max_length=120)
    script_id: str | None = Field(default=None, max_length=120)
    mode: str = Field(default="simplex", max_length=16)


class CompleteNodeIn(BaseModel):
    node_id: str = Field(..., min_length=1, max_length=80)
    score: float | None = Field(default=None, ge=0, le=100)
    is_passed: bool | None = None


class DuplexClassifyIn(BaseModel):
    text: str = Field(..., max_length=500)
    material_title: str = Field(default="", max_length=200)


@router.get("/scripts")
async def list_scripts(
    material_type: str | None = None,
    _user: User = Depends(get_current_user),
) -> dict:
    items = dh.list_scripts(material_type=material_type)
    return {"count": len(items), "items": items}


@router.get("/scripts/{script_id}")
async def get_script(
    script_id: str,
    user: User = Depends(get_current_user),
) -> dict:
    _check_basic_lesson_owner(script_id.strip(), int(user.id))
    script = dh.load_script(script_id)
    if script is None:
        raise HTTPException(404, "讲解脚本不存在或未发布")
    media = dh.resolve_playback_media(script)
    return {**dh.media_ready_script(script), **media}


@router.post("/sessions/start")
async def start_session(
    body: AnchorIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    if body.script_id:
        _check_basic_lesson_owner(body.script_id.strip(), int(user.id))
    script = dh.resolve_script(
        material_type=body.material_type,
        material_id=body.material_id,
        script_id=body.script_id,
    )
    if script is None:
        raise HTTPException(
            404,
            "该素材暂无讲解脚本，请先在内容页选择已配置的素材",
        )
    try:
        quota = await consume_quota(
            db,
            int(user.id),
            "dh_guided_lesson",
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
    session = dh.start_session(
        user_id=int(user.id),
        script=script,
        mode=body.mode,
    )
    media = dh.resolve_playback_media(script)
    await loop.ingest_event(
        db,
        user_id=int(user.id),
        module="dh",
        event_type="dh_session_start",
        payload={
            "session_id": session["session_id"],
            "script_id": script.get("script_id"),
            "material_id": script.get("material_id"),
            "playback_mode": media.get("playback_mode"),
        },
        event_id=f"dh_start_{session['session_id']}",
    )
    return {
        "session": session,
        "script": dh.media_ready_script(script),
        "quota": {
            "remaining": quota.get("remaining"),
            "limit": quota.get("limit"),
            "tier": quota.get("tier"),
        },
        **media,
    }


@router.get("/sessions/{session_id}")
async def get_session(
    session_id: str,
    user: User = Depends(get_current_user),
) -> dict:
    session = dh.get_session(session_id)
    if session is None or int(session.get("user_id") or 0) != int(user.id):
        raise HTTPException(404, "讲解会话不存在")
    return session


@router.post("/sessions/{session_id}/complete-node")
async def complete_node(
    session_id: str,
    body: CompleteNodeIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    session = dh.get_session(session_id)
    if session is None or int(session.get("user_id") or 0) != int(user.id):
        raise HTTPException(404, "讲解会话不存在")
    try:
        updated = dh.complete_node(
            session_id,
            node_id=body.node_id,
            score=body.score,
            is_passed=body.is_passed,
        )
    except KeyError as exc:
        raise HTTPException(404, "讲解会话不存在") from exc

    script_id = str(updated.get("script_id") or "")
    if body.score is not None:
        passed = (
            bool(body.is_passed)
            if body.is_passed is not None
            else float(body.score) >= 80
        )
        await loop.upsert_dh_read(
            db,
            user_id=int(user.id),
            script_id=script_id,
            node_id=body.node_id,
            score=float(body.score),
            is_passed=passed,
        )
        await loop.ingest_event(
            db,
            user_id=int(user.id),
            module="dh",
            event_type="dh_read_score",
            payload={
                "session_id": session_id,
                "script_id": script_id,
                "node_id": body.node_id,
                "score": body.score,
                "is_passed": passed,
                "material_id": updated.get("material_id"),
            },
            event_id=f"dh_read_{session_id}_{body.node_id}_{int(body.score)}",
        )
    else:
        await loop.ingest_event(
            db,
            user_id=int(user.id),
            module="dh",
            event_type="dh_node_complete",
            payload={
                "session_id": session_id,
                "script_id": script_id,
                "node_id": body.node_id,
                "material_id": updated.get("material_id"),
            },
            event_id=f"dh_node_{session_id}_{body.node_id}",
        )

    if updated.get("ended_at"):
        await loop.ingest_event(
            db,
            user_id=int(user.id),
            module="dh",
            event_type="dh_session_complete",
            payload={
                "session_id": session_id,
                "script_id": script_id,
                "material_id": updated.get("material_id"),
                "completed_nodes": updated.get("completed_nodes"),
            },
            event_id=f"dh_done_{session_id}",
        )
    return updated


@router.post("/duplex/classify")
async def duplex_classify(
    body: DuplexClassifyIn,
    _user: User = Depends(get_current_user),
) -> dict:
    return dh.classify_duplex_input(
        body.text,
        material_title=body.material_title,
    )
