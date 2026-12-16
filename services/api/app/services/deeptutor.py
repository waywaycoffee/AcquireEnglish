"""Server-side adapter for DeepTutor protocol 2.0 (HKUDS) turn WebSocket.

Provider surface used by AcquireEnglish (ECS only — never App-side keys):

- ``ask`` / ``run_turn`` — chat, immersive reading, oral coach turns
- ``generate_quiz_items`` / ``mastery_path_turn`` — quiz & mastery
- ``basic_lesson._generate_via_deeptutor`` — AI 私教 lesson plan JSON
  (title / goal / scene_list / vocab / notes)

Not provided by DeepTutor (other ECS services fill the gaps):

- DashScope CosyVoice TTS → OSS
- AcquireEnglish lexicon IPA / 词库 lookup (App WordLookupService)
- Slide / courseware bitmap rendering
"""

from __future__ import annotations

import asyncio
import json
import logging
import re
from dataclasses import dataclass
from typing import Any
from urllib.parse import urlparse

import httpx
from websockets.asyncio.client import connect
from websockets.exceptions import WebSocketException

from app.config import settings
from app.services import reading_usage, tutor_persona

log = logging.getLogger(__name__)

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
            "伴学服务暂未开通，请稍后重试"
        )
    return url


def kb_tools(*extra: str) -> list[str]:
    """HKUDS protocol tools when sidecar is configured."""
    if not is_configured():
        return list(extra)
    out: list[str] = ["kb"]
    for t in extra:
        if t and t not in out:
            out.append(t)
    if "reason" not in out:
        out.append("reason")
    return out


def build_start_turn_payload(
    *,
    capability: str,
    content: str,
    upstream_session_id: str | None = None,
    workspace_mode: str | None = None,
    reading_material_id: str | None = None,
    reading_viewport: dict[str, Any] | None = None,
    tools: list[str] | None = None,
    memory_excerpt: str | None = None,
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
    excerpt = (memory_excerpt or "").strip()
    if excerpt:
        payload["config"] = {
            "acquire_english_memory_excerpt": excerpt[:2000],
        }
        payload["history_references"] = [
            {
                "kind": "acquire_english_memory",
                "excerpt": excerpt[:2000],
            }
        ]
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
                        reading_usage.observe(
                            "deeptutor", meta.get("model") or event.get("model"),
                            meta.get("usage") or event.get("usage"),
                            meta.get("request_id") or event.get("request_id"),
                        )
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
    memory_excerpt: str | None = None,
) -> TurnResult:
    enriched = tutor_persona.apply_persona_to_messages(list(messages))
    excerpt = (memory_excerpt or "").strip()
    if excerpt:
        memory_msg = {
            "role": "system",
            "content": (
                "DeepTutor long-term memory excerpt for this learner "
                "(parallel to FSRS; do not contradict scheduled reviews):\n"
                f"{excerpt[:2000]}"
            ),
        }
        if enriched and enriched[0].get("role") == "system":
            enriched.insert(1, memory_msg)
        else:
            enriched.insert(0, memory_msg)
    payload = build_start_turn_payload(
        capability=capability,
        content=json.dumps(enriched, ensure_ascii=False),
        upstream_session_id=upstream_session_id,
        workspace_mode=workspace_mode,
        reading_material_id=reading_material_id,
        reading_viewport=reading_viewport,
        tools=kb_tools(),
        memory_excerpt=excerpt or None,
    )
    return await run_turn(url, payload)


async def ask_questions_turn(
    url: str,
    *,
    prompt: str,
    upstream_session_id: str | None = None,
    reading_material_id: str | None = None,
    passage: str = "",
    memory_excerpt: str | None = None,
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
        tools=kb_tools("reason"),
        memory_excerpt=memory_excerpt,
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


def _parse_json_object(text: str) -> dict[str, Any] | None:
    raw = (text or "").strip()
    if not raw:
        return None
    fenced = _JSON_FENCE.search(raw)
    if fenced:
        raw = fenced.group(1).strip()
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def _ndjson_objects(text: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for line in (text or "").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(row, dict):
            rows.append(row)
    return rows


def parse_mastery_path_payload(text: str) -> dict[str, Any]:
    """Normalize mastery_path reply → {title, summary, stages[]}."""
    obj = _parse_json_object(text)
    if obj:
        stages = obj.get("stages") or obj.get("steps") or obj.get("path")
        if not isinstance(stages, list):
            stages = []
        normalized: list[dict[str, Any]] = []
        for row in stages:
            if not isinstance(row, dict):
                continue
            normalized.append(
                {
                    "name": str(row.get("name") or row.get("title") or "").strip(),
                    "days": int(row.get("days") or row.get("duration_days") or 0),
                    "focus_words": [
                        str(w).strip()
                        for w in (row.get("focus_words") or row.get("words") or [])
                        if str(w).strip()
                    ][:40],
                    "tasks": [
                        str(t).strip()
                        for t in (row.get("tasks") or row.get("activities") or [])
                        if str(t).strip()
                    ][:12],
                }
            )
        summary = str(obj.get("summary") or obj.get("overview") or "").strip()
        title = str(obj.get("title") or obj.get("name") or "学习路径").strip()
        if normalized or summary:
            return {"title": title, "summary": summary, "stages": normalized}

    rows = _ndjson_objects(text)
    if rows:
        stages = []
        for row in rows:
            stages.append(
                {
                    "name": str(row.get("name") or row.get("stage") or "").strip(),
                    "days": int(row.get("days") or 0),
                    "focus_words": [
                        str(w).strip()
                        for w in (row.get("words") or row.get("focus_words") or [])
                        if str(w).strip()
                    ][:40],
                    "tasks": [
                        str(t).strip()
                        for t in (row.get("tasks") or [])
                        if str(t).strip()
                    ][:12],
                }
            )
        return {
            "title": "学习路径",
            "summary": (text or "").strip()[:2000],
            "stages": stages,
        }

    plain = (text or "").strip()
    return {
        "title": "学习路径",
        "summary": plain[:4000],
        "stages": [],
        "raw": True,
    }


def parse_oral_practice_payload(text: str) -> dict[str, Any]:
    obj = _parse_json_object(text)
    if obj:
        sentence = str(
            obj.get("sentence")
            or obj.get("reference")
            or obj.get("text")
            or ""
        ).strip()
        if sentence:
            return {
                "sentence": sentence[:500],
                "hint_zh": str(obj.get("hint_zh") or obj.get("hint") or "").strip()[
                    :500
                ],
                "focus_words": [
                    str(w).strip()
                    for w in (obj.get("focus_words") or obj.get("words") or [])
                    if str(w).strip()
                ][:12],
            }

    plain = (text or "").strip()
    for line in plain.splitlines():
        line = line.strip().strip('"').strip("'")
        if re.search(r"[A-Za-z]{3}", line) and len(line.split()) <= 30:
            return {
                "sentence": line[:500],
                "hint_zh": "",
                "focus_words": [],
                "raw": True,
            }
    return {"sentence": plain[:500], "hint_zh": "", "focus_words": [], "raw": True}


def parse_audio_overview_payload(text: str) -> dict[str, Any]:
    obj = _parse_json_object(text)
    if obj:
        sections = obj.get("sections") or obj.get("chapters")
        if isinstance(sections, list):
            normalized = [
                {
                    "title": str(s.get("title") or "").strip(),
                    "summary": str(s.get("summary") or s.get("body") or "").strip()[
                        :2000
                    ],
                }
                for s in sections
                if isinstance(s, dict)
            ]
        else:
            normalized = []
        outline = str(
            obj.get("outline") or obj.get("script") or obj.get("text") or ""
        ).strip()
        return {
            "outline": outline[:12_000],
            "sections": normalized,
            "audio_ready": bool(obj.get("audio_ready")),
        }
    return {
        "outline": (text or "").strip()[:12_000],
        "sections": [],
        "audio_ready": False,
        "raw": True,
    }


async def mastery_path_turn(
    url: str,
    *,
    prompt: str,
    upstream_session_id: str | None = None,
    memory_excerpt: str | None = None,
) -> tuple[dict[str, Any], TurnResult]:
    payload = build_start_turn_payload(
        capability="mastery_path",
        content=prompt,
        upstream_session_id=upstream_session_id,
        tools=kb_tools("plan"),
        memory_excerpt=memory_excerpt,
    )
    turn = await run_turn(url, payload)
    return parse_mastery_path_payload(turn.text), turn


async def oral_practice_turn(
    url: str,
    *,
    prompt: str,
    upstream_session_id: str | None = None,
    memory_excerpt: str | None = None,
) -> tuple[dict[str, Any], TurnResult]:
    payload = build_start_turn_payload(
        capability="chat",
        content=prompt,
        upstream_session_id=upstream_session_id,
        workspace_mode="oral_shadow",
        tools=kb_tools("reason"),
        memory_excerpt=memory_excerpt,
    )
    turn = await run_turn(url, payload)
    return parse_oral_practice_payload(turn.text), turn


async def audio_overview_turn(
    url: str,
    *,
    prompt: str,
    upstream_session_id: str | None = None,
    reading_material_id: str | None = None,
    memory_excerpt: str | None = None,
) -> tuple[dict[str, Any], TurnResult]:
    payload = build_start_turn_payload(
        capability="audio_overview",
        content=prompt,
        upstream_session_id=upstream_session_id,
        reading_material_id=reading_material_id,
        tools=kb_tools("summarize"),
        memory_excerpt=memory_excerpt,
    )
    turn = await run_turn(url, payload)
    return parse_audio_overview_payload(turn.text), turn


async def generate_quiz_items(
    url: str,
    *,
    material_id: str,
    passage: str,
    count: int = 3,
    upstream_session_id: str | None = None,
    memory_excerpt: str | None = None,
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
        memory_excerpt=memory_excerpt,
    )
    return parse_quiz_payload(turn.text), turn


# ── DeepTutor Memory (HTTP, parallel to AE FSRS) ─────────────────────────
#
# AcquireEnglish learn-loop events remain the source of truth for review
# scheduling (FSRS). DeepTutor Memory is an additional long-term tutor layer
# on the 5060 Ti sidecar (GET/PUT /api/memory/doc/L2/chat per HKUDS docs).

_MEMORY_LAYER = "L2"
_MEMORY_SURFACE = "chat"
_MAX_NOTES_PER_LEARNER = 48
_MEMORY_NOTE_MAX = 400
_SECTION_MARKER = re.compile(r"^<!--\s*ae-learner:(\d+)\s*-->\s*$", re.MULTILINE)


def memory_http_base() -> str:
    override = (settings.deeptutor_http_url or "").strip().rstrip("/")
    if override:
        return override
    ws = endpoint()
    if not ws:
        return ""
    parsed = urlparse(ws)
    if not parsed.hostname:
        return ""
    scheme = "https" if parsed.scheme == "wss" else "http"
    port = parsed.port or (443 if scheme == "https" else 80)
    return f"{scheme}://{parsed.hostname}:{port}"


def memory_enabled() -> bool:
    return bool(memory_http_base())


def learner_memory_marker(user_id: int) -> str:
    return f"<!-- ae-learner:{int(user_id)} -->"


def learner_memory_heading(user_id: int) -> str:
    return f"### AcquireEnglish learner {int(user_id)}"


def extract_learner_memory_section(content: str, user_id: int) -> str:
    """Return markdown bullets for one learner inside the shared L2/chat doc."""
    text = content or ""
    marker = learner_memory_marker(user_id)
    start = text.find(marker)
    if start < 0:
        return ""
    rest = text[start + len(marker) :]
    next_m = _SECTION_MARKER.search(rest)
    body = rest[: next_m.start()] if next_m else rest
    lines = [
        ln.strip()
        for ln in body.splitlines()
        if ln.strip().startswith("-")
    ]
    return "\n".join(lines[-24:])


def append_learner_memory_note(content: str, user_id: int, note: str) -> str:
    """Pure merge helper — append one bullet under the learner section."""
    clean = " ".join((note or "").split())[:_MEMORY_NOTE_MAX]
    if not clean:
        return content or ""
    marker = learner_memory_marker(user_id)
    heading = learner_memory_heading(user_id)
    bullet = f"- {clean}"
    text = content or ""
    if marker not in text:
        block = f"\n\n{marker}\n{heading}\n{bullet}\n"
        return (text.rstrip() + block).lstrip()

    start = text.find(marker)
    rest = text[start + len(marker) :]
    next_m = _SECTION_MARKER.search(rest)
    end = start + len(marker) + (next_m.start() if next_m else len(rest))
    section_body = rest[: next_m.start()] if next_m else rest
    bullets = [
        ln
        for ln in section_body.splitlines()
        if ln.strip().startswith("-")
    ]
    bullets.append(bullet)
    bullets = bullets[-_MAX_NOTES_PER_LEARNER:]
    new_section = f"{marker}\n{heading}\n" + "\n".join(bullets) + "\n"
    return text[:start].rstrip() + "\n\n" + new_section + (text[end:].lstrip() if end < len(text) else "")


async def _memory_get_doc() -> str:
    base = memory_http_base()
    if not base:
        return ""
    url = f"{base}/api/memory/doc/{_MEMORY_LAYER}/{_MEMORY_SURFACE}"
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            response = await client.get(url)
            if response.status_code == 404:
                return ""
            response.raise_for_status()
            payload = response.json()
    except (httpx.HTTPError, ValueError, TypeError):
        return ""
    return str(payload.get("content") or "")


async def _memory_put_doc(content: str) -> bool:
    base = memory_http_base()
    if not base:
        return False
    url = f"{base}/api/memory/doc/{_MEMORY_LAYER}/{_MEMORY_SURFACE}"
    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.put(url, json={"content": content})
            response.raise_for_status()
    except httpx.HTTPError:
        return False
    return True


async def fetch_learner_memory_excerpt(user_id: int) -> str:
    """Inbound: pull tutor memory for start_turn / tutor session (no-op if unset)."""
    if not memory_enabled():
        return ""
    raw = await _memory_get_doc()
    if not raw:
        return ""
    return extract_learner_memory_section(raw, user_id).strip()


async def push_learner_memory_note(
    user_id: int,
    *,
    note: str,
    kind: str = "event",
) -> bool:
    """Outbound: append a short trace note to DeepTutor L2/chat (not FSRS)."""
    if not memory_enabled():
        return False
    prefix = f"[{kind}]" if kind else ""
    line = f"{prefix} {note}".strip()
    raw = await _memory_get_doc()
    merged = append_learner_memory_note(raw, user_id, line)
    ok = await _memory_put_doc(merged)
    if ok:
        log.debug("deeptutor memory note uid=%s kind=%s", user_id, kind)
    return ok


async def push_memory_summary(
    user_id: int,
    *,
    summary: str,
    kind: str = "tutor",
) -> bool:
    """Backward-compatible name for outbound memory writes."""
    return await push_learner_memory_note(user_id, note=summary, kind=kind)


# Legacy stub kept for imports/tests; delegates to real push when configured.
async def push_memory_summary_stub(
    user_id: int,
    *,
    summary: str,
    kind: str = "tutor",
) -> None:
    try:
        await push_memory_summary(user_id, summary=summary, kind=kind)
    except Exception:
        log.debug("deeptutor memory push skipped", exc_info=True)
