"""Learn-loop API: events, levels, goals, tutor sessions, today completion."""

from __future__ import annotations

from typing import Any

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import deeptutor
from app.services import learn_loop as loop
from app.services.commerce.quotas import QuotaExhausted, consume_quota
from app.services.llm_env import resolve_deepseek

router = APIRouter(prefix="/learn-loop", tags=["learn-loop"])

_TUTOR_SYSTEM = (
    "你是爱快英语的 AI 导师，面向中文学习者。"
    "用简洁中文讲解，必要处夹带英文例句；不要编造用户没给的素材细节。"
    "若问题适合数字人跟读精讲，在回复末尾用一行提示：可点「数字人精讲」练开口。"
    "不要输出 Markdown 标题；段落短、可扫读。"
)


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


class TutorAskIn(BaseModel):
    message: str = Field(..., min_length=1, max_length=2000)
    session_id: str = Field(default="", max_length=64)
    material_id: str = Field(default="", max_length=120)
    material_type: str = Field(default="", max_length=40)
    history: list[dict[str, str]] = Field(default_factory=list)


class QuizItemIn(BaseModel):
    item_id: str | None = Field(default=None, max_length=64)
    source_material_id: str = Field(default="", max_length=120)
    item_type: str = Field(default="mcq", max_length=32)
    stem: str = Field(default="", max_length=4000)
    answer: str = Field(default="", max_length=2000)
    level: str = Field(default="", max_length=16)
    payload: dict[str, Any] | None = None


def _tutor_fallback_reply(
    *,
    message: str,
    material_id: str,
    material_type: str,
) -> str:
    mid = (material_id or "").strip() or "当前素材"
    mtype = (material_type or "").strip() or "general"
    q = (message or "").strip()
    if "区别" in q or "compare" in q.lower() or "vs" in q.lower():
        return (
            f"围绕「{mid}」：先记住核心用法，再对比近义表达的搭配差异。"
            "举例时各造一句短英文，跟读一遍。可点「数字人精讲」练开口。"
        )
    if mtype == "word":
        return (
            f"单词「{mid}」：先看词义与搭配，再放进一句生活场景。"
            "记住拼写后跟读例句。可点「数字人精讲」练开口。"
        )
    if mtype == "chunk":
        return (
            f"语块「{mid}」常用来组织因果或结果。"
            "先听懂例句，再口头复述。可点「数字人精讲」练开口。"
        )
    return (
        "我先帮你拆开问题：抓住关键词、对照例句、再开口跟读。"
        "需要示范跟读时，点「数字人精讲」。"
    )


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


async def _legacy_tutor_reply(
    llm: dict[str, str], messages: list[dict[str, str]],
) -> tuple[str, str, str]:
    reply, source, model = "", "fallback", ""
    try:
        async with httpx.AsyncClient(timeout=45.0) as client:
            response = await client.post(
                f"{llm['base']}/chat/completions",
                headers={
                    "Authorization": f"Bearer {llm['key']}",
                    "Content-Type": "application/json",
                },
                json={
                    "model": llm["model"],
                    "temperature": 0.4,
                    "max_tokens": 700,
                    "messages": messages,
                },
            )
            response.raise_for_status()
            payload = response.json()
        reply = str(
            (((payload.get("choices") or [{}])[0].get("message") or {}).get("content"))
            or ""
        ).strip()
        if reply:
            source = "deepseek"
            model = llm["model"]
    except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError):
        reply = ""
    return reply, source, model


@router.post("/tutor/ask")
async def tutor_ask(
    body: TutorAskIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    """ECS DeepSeek proxy for AI-tutor turns (no vendor keys in the App)."""
    message = (body.message or "").strip()
    if not message:
        raise HTTPException(400, "请输入问题")

    session_id = (body.session_id or "").strip()
    if not session_id:
        started = await loop.start_tutor_session(
            db,
            user_id=int(user.id),
            material_id=body.material_id,
            intent=body.material_type or "general",
        )
        session_id = str(started.get("session_id") or "")

    tutor_endpoint = deeptutor.endpoint()
    llm = {} if tutor_endpoint else resolve_deepseek()
    reply = ""
    source = "fallback"
    model = ""
    if tutor_endpoint or llm.get("key"):
        context_bits = []
        if body.material_type or body.material_id:
            context_bits.append(
                f"当前素材：{body.material_type or 'misc'}/{body.material_id or '-'}"
            )
        system = _TUTOR_SYSTEM
        if context_bits:
            system = system + "\n" + "；".join(context_bits)
        messages: list[dict[str, str]] = [{"role": "system", "content": system}]
        for row in body.history[-8:]:
            role = str(row.get("role") or "").strip().lower()
            content = str(row.get("content") or "").strip()
            if role in {"user", "assistant"} and content:
                messages.append({"role": role, "content": content[:1500]})
        messages.append({"role": "user", "content": message[:2000]})
        if tutor_endpoint:
            try:
                reply = await deeptutor.ask(tutor_endpoint, messages)
            except deeptutor.DeepTutorUnavailable as exc:
                raise HTTPException(503, "DeepTutor 暂时无法答疑，请稍后重试") from exc
            source = "deeptutor"
            model = "deeptutor/chat"
        else:
            reply, source, model = await _legacy_tutor_reply(llm, messages)

    if not reply:
        reply = _tutor_fallback_reply(
            message=message,
            material_id=body.material_id,
            material_type=body.material_type,
        )
        source = "fallback"

    if session_id:
        try:
            await loop.touch_tutor_session(
                db,
                user_id=int(user.id),
                session_id=session_id,
                turns_delta=1,
                meta_patch={"last_ask": message[:200]},
            )
        except KeyError:
            pass

    await loop.ingest_event(
        db,
        user_id=int(user.id),
        module="tutor",
        event_type="tutor_ask",
        payload={
            "session_id": session_id,
            "material_id": body.material_id,
            "material_type": body.material_type,
            "source": source,
        },
    )

    return {
        "reply": reply,
        "session_id": session_id,
        "source": source,
        "model": model,
        "suggest_guided_lesson": True,
        "material_id": body.material_id,
        "material_type": body.material_type,
    }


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
