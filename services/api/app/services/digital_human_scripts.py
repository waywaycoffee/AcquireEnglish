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
    for path in scripts_root().glob("*.json"):
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(payload, dict):
            continue
        if str(payload.get("status") or "") != "published":
            continue
        if str(payload.get("material_id") or "").lower() != mid:
            continue
        if mtype and str(payload.get("material_type") or "").lower() != mtype:
            continue
        return payload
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
            "reply": "这篇长文批改与学习规划请去 AI 导师。我先带你把当前素材讲完。",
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
