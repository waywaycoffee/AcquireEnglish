"""Digital-human guided-lesson scripts (PRD: 素材锚定讲解大纲).

Scripts live under ``services/api/data/dh_scripts/*.json``.
Pregenerated media keys (OSS)::

    dh_video/{material_type}/{material_id}/v{script_version}.mp4
"""

from __future__ import annotations

import json
import time
import uuid
from pathlib import Path
from typing import Any

_ROOT = Path(__file__).resolve().parents[2] / "data" / "dh_scripts"
_SESSIONS: dict[str, dict[str, Any]] = {}


def scripts_root() -> Path:
    _ROOT.mkdir(parents=True, exist_ok=True)
    return _ROOT


def pregen_video_key(material_type: str, material_id: str, version: int) -> str:
    mt = (material_type or "misc").strip().lower() or "misc"
    mid = (material_id or "item").strip().lower() or "item"
    return f"dh_video/{mt}/{mid}/v{int(version)}.mp4"


def list_scripts(*, material_type: str | None = None) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for path in sorted(scripts_root().glob("*.json")):
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(payload, dict):
            continue
        if material_type and str(payload.get("material_type") or "") != material_type:
            continue
        if str(payload.get("status") or "draft") != "published":
            continue
        out.append(_catalog_row(payload))
    return out


def load_script(script_id: str) -> dict[str, Any] | None:
    sid = (script_id or "").strip()
    if not sid or "/" in sid or ".." in sid:
        return None
    path = scripts_root() / f"{sid}.json"
    # Also allow lookup by material_id filename prefix.
    if not path.is_file():
        for candidate in scripts_root().glob("*.json"):
            try:
                payload = json.loads(candidate.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if str(payload.get("script_id") or "") == sid:
                return payload
            if str(payload.get("material_id") or "") == sid:
                return payload
        # AI 导师基础课：media_cache_dir/basic_lessons/scripts/{id}.json
        try:
            from app.services import basic_lesson_store as bls

            generated = bls.load_script_by_id(sid)
            if generated:
                return generated
        except Exception:  # noqa: BLE001
            pass
        return None
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return payload if isinstance(payload, dict) else None


def resolve_script(
    *,
    material_type: str,
    material_id: str,
    script_id: str | None = None,
) -> dict[str, Any] | None:
    if script_id:
        hit = load_script(script_id)
        if hit:
            return hit
    mid = (material_id or "").strip().lower()
    mtype = (material_type or "").strip().lower()
    type_fallback: dict[str, Any] | None = None
    for path in scripts_root().glob("*.json"):
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(payload, dict):
            continue
        if str(payload.get("status") or "") != "published":
            continue
        ptype = str(payload.get("material_type") or "").lower()
        pid = str(payload.get("material_id") or "").lower()
        if mtype and ptype and ptype != mtype:
            continue
        if pid == mid:
            return payload
        # Type-level generic scripts (e.g. reading/generic, word/library).
        if type_fallback is None and pid in {"generic", "*", "default"}:
            type_fallback = payload
        if (
            type_fallback is None
            and mtype == "word"
            and pid
            and (mid == pid or mid.startswith(pid) or pid in mid)
        ):
            type_fallback = payload
    if type_fallback is not None:
        # Clone so callers can stamp the real material_id without mutating file.
        cloned = dict(type_fallback)
        if mid:
            cloned = {**cloned, "material_id": material_id}
        return cloned
    # Last resort: any published script of the same material_type.
    if mtype:
        for path in scripts_root().glob("*.json"):
            try:
                payload = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if not isinstance(payload, dict):
                continue
            if str(payload.get("status") or "") != "published":
                continue
            if str(payload.get("material_type") or "").lower() != mtype:
                continue
            return {**payload, "material_id": material_id or payload.get("material_id")}
    return None


def start_session(
    *,
    user_id: int,
    script: dict[str, Any],
    mode: str = "simplex",
) -> dict[str, Any]:
    session_id = f"dhs_{uuid.uuid4().hex[:16]}"
    session = {
        "session_id": session_id,
        "user_id": user_id,
        "script_id": str(script.get("script_id") or ""),
        "material_type": str(script.get("material_type") or ""),
        "material_id": str(script.get("material_id") or ""),
        "mode": mode if mode in {"simplex", "duplex"} else "simplex",
        "started_at": int(time.time()),
        "ended_at": None,
        "node_index": 0,
        "completed_nodes": [],
        "read_scores": {},
    }
    _SESSIONS[session_id] = session
    return session


def get_session(session_id: str) -> dict[str, Any] | None:
    return _SESSIONS.get((session_id or "").strip())


def complete_node(
    session_id: str,
    *,
    node_id: str,
    score: float | None = None,
    is_passed: bool | None = None,
) -> dict[str, Any]:
    session = get_session(session_id)
    if session is None:
        raise KeyError(session_id)
    nid = (node_id or "").strip()
    if nid and nid not in session["completed_nodes"]:
        session["completed_nodes"].append(nid)
    if nid and score is not None:
        prev = session["read_scores"].get(nid) or {}
        best = max(float(prev.get("score") or 0), float(score))
        passed = bool(is_passed) if is_passed is not None else best >= 80
        if prev.get("is_passed"):
            passed = True
        session["read_scores"][nid] = {
            "score": best,
            "is_passed": passed,
        }
    script = load_script(str(session.get("script_id") or "")) or {}
    segments = script.get("segments") if isinstance(script.get("segments"), list) else []
    session["node_index"] = min(
        len(session["completed_nodes"]),
        max(0, len(segments) - 1),
    )
    if len(session["completed_nodes"]) >= len(segments) and segments:
        session["ended_at"] = int(time.time())
    return session


def classify_duplex_input(text: str, *, material_title: str = "") -> dict[str, str]:
    """PRD table 5 — restricted duplex topic lock."""
    raw = (text or "").strip()
    lower = raw.lower()
    if not raw:
        return {"kind": "empty", "action": "ignore", "reply": ""}
    if any(k in lower for k in ("再读", "慢一点", "慢点", "again", "slower", "repeat")):
        return {
            "kind": "playback",
            "action": "repeat",
            "reply": "好，我再用慢速读一遍当前句。",
        }
    if any(
        k in raw
        for k in (
            "作文",
            "写一篇",
            "学习计划",
            "规划",
            "批改全文",
        )
    ):
        return {
            "kind": "out_of_scope",
            "action": "handoff_tutor",
            "reply": "这篇长文批改与学习规划请去伴学。我先带你把当前素材讲完。",
        }
    if any(
        k in raw
        for k in (
            "天气",
            "笑话",
            "吃什么",
            "无聊",
            "聊天",
        )
    ) or any(k in lower for k in ("weather", "joke", "chat")):
        title = material_title or "当前内容"
        return {
            "kind": "offtopic",
            "action": "pullback",
            "reply": f"我们现在学的是「{title}」，先继续这个内容。",
        }
    return {
        "kind": "on_topic",
        "action": "answer",
        "reply": "",
    }


def _catalog_row(payload: dict[str, Any]) -> dict[str, Any]:
    version = int(payload.get("version") or 1)
    mtype = str(payload.get("material_type") or "")
    mid = str(payload.get("material_id") or "")
    return {
        "script_id": str(payload.get("script_id") or ""),
        "title": str(payload.get("title") or ""),
        "material_type": mtype,
        "material_id": mid,
        "version": version,
        "segment_count": len(payload.get("segments") or []),
        "pregen_video_key": pregen_video_key(mtype, mid, version),
    }


_MEDIA_URL_FIELDS = ("narration_audio_url", "demo_audio_url", "video_url")


def _playable_url(value: str) -> str:
    """Relative media key → signed/public URL. Absolute URLs pass through."""
    raw = (value or "").strip()
    if not raw or "://" in raw:
        return raw
    try:
        from app.services.oss_storage import public_url_for_relative

        return public_url_for_relative(raw) or raw
    except Exception:  # noqa: BLE001 — OSS is optional in local dev
        return raw


def media_ready_script(script: dict[str, Any]) -> dict[str, Any]:
    """Copy of the script whose segment media keys become playable URLs.

    Baked lesson audio lives in OSS as a relative key (baked once per segment
    line so the lesson speaks one persona voice instead of device TTS).
    """
    prepared: list[Any] = []
    for seg in script.get("segments") or []:
        if not isinstance(seg, dict):
            prepared.append(seg)
            continue
        row = dict(seg)
        for field in _MEDIA_URL_FIELDS:
            if str(row.get(field) or "").strip():
                row[field] = _playable_url(str(row[field]))
        prepared.append(row)
    return {**script, "segments": prepared}


def resolve_playback_media(script: dict[str, Any]) -> dict[str, Any]:
    """Pregen OSS hit → realtime URL on script → text/board degrade (PRD M2)."""
    version = int(script.get("version") or 1)
    mtype = str(script.get("material_type") or "")
    mid = str(script.get("material_id") or "")
    key = pregen_video_key(mtype, mid, version)
    video_url = ""
    audio_url = ""
    mode = "degraded"  # text + board only
    # Explicit URLs on script win as "realtime" fallback.
    for seg in script.get("segments") or []:
        if not isinstance(seg, dict):
            continue
        if not video_url and str(seg.get("video_url") or "").strip():
            video_url = str(seg.get("video_url")).strip()
        if not audio_url and str(seg.get("demo_audio_url") or "").strip():
            audio_url = _playable_url(str(seg.get("demo_audio_url")))
    try:
        from app.services.oss_storage import public_url_for_relative

        pregen = public_url_for_relative(key)
        if pregen:
            video_url = pregen
            mode = "pregen"
    except Exception:  # noqa: BLE001 — optional OSS
        pass
    if mode != "pregen":
        if video_url:
            mode = "realtime"
        elif audio_url:
            mode = "audio"
        else:
            mode = "degraded"
    return {
        "playback_mode": mode,
        "pregen_video_key": key,
        "video_url": video_url,
        "audio_url": audio_url,
        "degraded": mode == "degraded",
    }
