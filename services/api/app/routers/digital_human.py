"""Digital-human guided lessons (PRD: 唤起式讲解，素材锚定)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services import digital_human_scripts as dh

router = APIRouter(prefix="/digital-human", tags=["digital-human"])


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
    _user: User = Depends(get_current_user),
) -> dict:
    script = dh.load_script(script_id)
    if script is None:
        raise HTTPException(404, "讲解脚本不存在或未发布")
    return script


@router.post("/sessions/start")
async def start_session(
    body: AnchorIn,
    user: User = Depends(get_current_user),
) -> dict:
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
    session = dh.start_session(
        user_id=int(user.id),
        script=script,
        mode=body.mode,
    )
    return {
        "session": session,
        "script": script,
        "pregen_video_key": dh.pregen_video_key(
            str(script.get("material_type") or ""),
            str(script.get("material_id") or ""),
            int(script.get("version") or 1),
        ),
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
