"""Server-side adapter for DeepTutor protocol 2.0 (HKUDS) turn WebSocket."""

from __future__ import annotations

import asyncio
import json
import re
from dataclasses import dataclass
from typing import Any

from websockets.asyncio.client import connect
from websockets.exceptions import WebSocketException

from app.config import settings

PROTOCOL_VERSION = "2.0"
_TERMINAL_ERROR_TYPES = frozenset({"protocol_error", "error"})
_IGNORE_TYPES = frozenset({"user_question"})
_MAX_REPLY_CHARS = 24_000


def endpoint() -> str:
    return (settings.deeptutor_ws_url or "").strip()


def is_configured() -> bool:
    return bool(endpoint())


class DeepTutorUnavailable(RuntimeError):
    """Upstream DeepTutor could not complete the turn."""


class DeepTutorNotConfigured(RuntimeError):
    """DEEPTUTOR_WS_URL is unset on this API host."""


def require_endpoint() -> str:
    url = endpoint()
    if not url:
        raise DeepTutorNotConfigured(
            "DeepTutor 未配置：请在 ECS 环境变量设置 DEEPTUTOR_WS_URL（5060 Ti 侧载 WS 地址）"
        )
    return url


def build_start_turn_payload(
    *,
    capability: str,
    content: str,
    upstream_session_id: str | None = None,
    workspace_mode: str | None = None,
    reading_material_id: str | None = None,
    reading_viewport: dict[str, Any] | None = None,
    tools: list[str] | None = None,
) -> dict[str, Any]:
    payload: dict[str, Any] = {
        "type": "start_turn",
        "protocol_version": PROTOCOL_VERSION,
        "capability": capability,
        "tools": tools or [],
        "content": content,
    }
    if upstream_session_id:
        payload["session_id"] = upstream_session_id
    if workspace_mode:
        payload["workspace_mode"] = workspace_mode
    if reading_material_id:
        payload["reading_material_id"] = reading_material_id
    if reading_viewport:
        payload["reading_viewport"] = reading_viewport
    return payload


@dataclass(frozen=True)
class TurnResult:
    text: str
    upstream_session_id: str | None
    capability: str
    status: str | None


async def run_turn(url: str, payload: dict[str, Any]) -> TurnResult:
    capability = str(payload.get("capability") or "chat")
    chunks: list[str] = []
    size = 0
    upstream_session_id: str | None = None
    status: str | None = None
    try:
        async with asyncio.timeout(90):
            async with connect(url, open_timeout=5, close_timeout=1) as socket:
                await socket.send(json.dumps(payload, ensure_ascii=False))
                async for raw in socket:
                    event = json.loads(raw)
                    kind = event.get("type")
                    if kind in _TERMINAL_ERROR_TYPES:
                        detail = str(event.get("content") or "").strip()
                        raise DeepTutorUnavailable(detail or "DeepTutor turn error")
                    if kind in _IGNORE_TYPES:
                        continue
                    sid = str(event.get("session_id") or "").strip()
                    if sid:
                        upstream_session_id = sid
                    if kind == "content" and isinstance(event.get("content"), str):
                        chunk = event["content"]
                        size += len(chunk)
                        if size > _MAX_REPLY_CHARS:
                            raise DeepTutorUnavailable("DeepTutor reply too large")
                        chunks.append(chunk)
                    if kind == "done":
                        meta = event.get("metadata") or {}
                        status = str(meta.get("status") or "").strip() or None
                        sid = str(event.get("session_id") or "").strip()
                        if sid:
                            upstream_session_id = sid
                        reply = "".join(chunks).strip()
                        if reply and status in {None, "completed"}:
                            return TurnResult(
                                text=reply,
                                upstream_session_id=upstream_session_id,
                                capability=capability,
                                status=status,
                            )
                        break
    except DeepTutorUnavailable:
        raise
    except (TimeoutError, OSError, WebSocketException, ValueError) as exc:
        raise DeepTutorUnavailable() from exc
    raise DeepTutorUnavailable()


async def ask(
    url: str,
    messages: list[dict[str, str]],
    *,
    upstream_session_id: str | None = None,
    capability: str = "chat",
    workspace_mode: str | None = None,
    reading_material_id: str | None = None,
    reading_viewport: dict[str, Any] | None = None,
) -> TurnResult:
    payload = build_start_turn_payload(
        capability=capability,
        content=json.dumps(messages, ensure_ascii=False),
        upstream_session_id=upstream_session_id,
        workspace_mode=workspace_mode,
        reading_material_id=reading_material_id,
        reading_viewport=reading_viewport,
    )
    return await run_turn(url, payload)


async def ask_questions_turn(
    url: str,
    *,
    prompt: str,
    upstream_session_id: str | None = None,
    reading_material_id: str | None = None,
    passage: str = "",
) -> TurnResult:
    viewport: dict[str, Any] | None = None
    if passage.strip():
        viewport = {"selection": passage.strip()[:4000]}
    payload = build_start_turn_payload(
        capability="ask_questions",
        content=prompt,
        upstream_session_id=upstream_session_id,
        workspace_mode="immersive_reading" if passage.strip() else None,
        reading_material_id=reading_material_id,
        reading_viewport=viewport,
        tools=["reason"],
    )
    return await run_turn(url, payload)


_JSON_FENCE = re.compile(r"```(?:json)?\s*([\s\S]*?)```", re.IGNORECASE)


def _coerce_quiz_row(obj: Any) -> dict[str, Any] | None:
    if not isinstance(obj, dict):
        return None
    stem = str(
        obj.get("stem")
        or obj.get("question")
        or obj.get("prompt")
        or obj.get("text")
        or ""
    ).strip()
    if not stem:
        return None
    answer = str(
        obj.get("answer")
        or obj.get("correct")
        or obj.get("correct_answer")
        or obj.get("key")
        or ""
    ).strip()
    options = obj.get("options") or obj.get("choices") or obj.get("answers")
    item_type = "mcq" if isinstance(options, list) and options else str(
        obj.get("item_type") or obj.get("type") or "open"
    )[:32]
    payload: dict[str, Any] = {}
    if isinstance(options, list):
        payload["options"] = [str(o).strip() for o in options if str(o).strip()]
    explanation = str(obj.get("explanation") or obj.get("rationale") or "").strip()
    if explanation:
        payload["explanation"] = explanation
    level = str(obj.get("level") or obj.get("difficulty") or "").strip()
    return {
        "stem": stem[:4000],
        "answer": answer[:2000],
        "item_type": item_type,
        "level": level[:16],
        "payload": payload,
    }


def parse_quiz_payload(text: str) -> list[dict[str, Any]]:
    raw = (text or "").strip()
    if not raw:
        return []

    fenced = _JSON_FENCE.search(raw)
    if fenced:
        raw = fenced.group(1).strip()

    # Whole-body JSON
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        parsed = None

    items: list[dict[str, Any]] = []
    if isinstance(parsed, list):
        for row in parsed:
            coerced = _coerce_quiz_row(row)
            if coerced:
                items.append(coerced)
    elif isinstance(parsed, dict):
        bucket = parsed.get("questions") or parsed.get("items") or parsed.get("quiz")
        if isinstance(bucket, list):
            for row in bucket:
                coerced = _coerce_quiz_row(row)
                if coerced:
                    items.append(coerced)
        else:
            coerced = _coerce_quiz_row(parsed)
            if coerced:
                items.append(coerced)

    if items:
        return items

    # NDJSON lines
    for line in raw.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        coerced = _coerce_quiz_row(row)
        if coerced:
            items.append(coerced)

    if items:
        return items

    # Plain-text fallback — one open question
    return [
        {
            "stem": raw[:4000],
            "answer": "",
            "item_type": "open",
            "level": "",
            "payload": {"raw": True},
        }
    ]


async def generate_quiz_items(
    url: str,
    *,
    material_id: str,
    passage: str,
    count: int = 3,
    upstream_session_id: str | None = None,
) -> tuple[list[dict[str, Any]], TurnResult]:
    prompt = (
        f"Based on the English learning material below, write {count} quiz questions "
        f"for a Chinese learner. Return ONLY a JSON array; each object must include "
        f'"stem", "answer", and optional "options" (4 strings for MCQ) and "explanation".\n\n'
        f"Material id: {material_id or 'general'}\n\n"
        f"{passage.strip()[:6000]}"
    )
    turn = await ask_questions_turn(
        url,
        prompt=prompt,
        upstream_session_id=upstream_session_id,
        reading_material_id=material_id or None,
        passage=passage,
    )
    return parse_quiz_payload(turn.text), turn


async def push_memory_summary_stub(*_args: Any, **_kwargs: Any) -> None:
    """Optional DeepTutor memory API hook; AE FSRS stays learn-loop events only."""
    return None