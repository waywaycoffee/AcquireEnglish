"""Curriculum sessions keyed by authenticated user id.

Persists lightweight state JSON in Redis when
`tutor_curriculum_redis_url` or `tutor_gpu_redis_url` is set.
Falls back to in-memory dict when Redis is unavailable (never crashes).
"""

from __future__ import annotations

import json
import logging
import threading
import time
from pathlib import Path
from typing import Any, Dict

from app.config import settings

from .fsm import TutorSession
from .memory import Memory

logger = logging.getLogger(__name__)

_lock = threading.RLock()
_sessions: Dict[str, TutorSession] = {}
_memory: Memory | None = None

_SESSION_TTL_SEC = 6 * 60 * 60
_REDIS_KEY_PREFIX = "tutor_curriculum:session:"
_redis_client: Any | None = None
_redis_checked = False


def _db_path() -> Path:
    root = Path(settings.media_cache_dir).expanduser() / "tutor_curriculum"
    root.mkdir(parents=True, exist_ok=True)
    return root / "tutor.db"


def shared_memory() -> Memory:
    global _memory
    with _lock:
        if _memory is None:
            _memory = Memory(_db_path())
        return _memory


def _redis_url() -> str:
    url = (
        getattr(settings, "tutor_curriculum_redis_url", "") or ""
    ).strip() or (getattr(settings, "tutor_gpu_redis_url", "") or "").strip()
    return url


def _get_redis() -> Any | None:
    """Lazy sync Redis client; None when unset or unreachable."""
    global _redis_client, _redis_checked
    if _redis_checked:
        return _redis_client
    with _lock:
        if _redis_checked:
            return _redis_client
        _redis_checked = True
        url = _redis_url()
        if not url:
            return None
        try:
            import redis  # type: ignore

            client = redis.Redis.from_url(
                url,
                decode_responses=True,
                socket_connect_timeout=1.5,
                socket_timeout=1.5,
            )
            client.ping()
            _redis_client = client
            logger.info("tutor_curriculum Redis session store ready")
        except Exception as exc:  # noqa: BLE001 — never crash callers
            logger.warning("tutor_curriculum Redis unavailable: %s", exc)
            _redis_client = None
        return _redis_client


def _redis_key(user_id: str) -> str:
    return f"{_REDIS_KEY_PREFIX}{user_id}"


def _snapshot(session: TutorSession) -> dict[str, Any]:
    history = [
        [role, text]
        for role, text in (session.history or [])
        if isinstance(role, str) and isinstance(text, str)
    ]
    return {
        "user_id": session.user_id,
        "state": session.state,
        "history": history[-16:],
        "new_words": list(session.new_words or []),
        "wrong_streak": int(session.wrong_streak or 0),
        "updated_at": time.time(),
    }


def _apply_snapshot(session: TutorSession, data: dict[str, Any]) -> None:
    state = str(data.get("state") or "").strip()
    if state:
        session.state = state
    raw_hist = data.get("history") or []
    history: list[tuple[str, str]] = []
    if isinstance(raw_hist, list):
        for item in raw_hist:
            if (
                isinstance(item, (list, tuple))
                and len(item) >= 2
                and isinstance(item[0], str)
                and isinstance(item[1], str)
            ):
                history.append((item[0], item[1]))
    session.history = history
    words = data.get("new_words") or []
    session.new_words = (
        [str(w) for w in words if str(w).strip()]
        if isinstance(words, list)
        else []
    )
    try:
        session.wrong_streak = int(data.get("wrong_streak") or 0)
    except (TypeError, ValueError):
        session.wrong_streak = 0


def _load_from_redis(user_id: str) -> dict[str, Any] | None:
    client = _get_redis()
    if client is None:
        return None
    try:
        raw = client.get(_redis_key(user_id))
        if not raw:
            return None
        data = json.loads(raw)
        return data if isinstance(data, dict) else None
    except Exception as exc:  # noqa: BLE001
        logger.warning("tutor_curriculum Redis get failed: %s", exc)
        return None


def persist_session(session: TutorSession) -> None:
    """Best-effort write of session snapshot to Redis."""
    client = _get_redis()
    if client is None:
        return
    try:
        payload = json.dumps(_snapshot(session), ensure_ascii=False)
        client.setex(_redis_key(session.user_id), _SESSION_TTL_SEC, payload)
    except Exception as exc:  # noqa: BLE001
        logger.warning("tutor_curriculum Redis set failed: %s", exc)


def _delete_redis(user_id: str) -> None:
    client = _get_redis()
    if client is None:
        return
    try:
        client.delete(_redis_key(user_id))
    except Exception as exc:  # noqa: BLE001
        logger.warning("tutor_curriculum Redis delete failed: %s", exc)


def get_or_create_session(user_id: str | int) -> TutorSession:
    key = str(user_id)
    mem = shared_memory()
    with _lock:
        session = _sessions.get(key)
        if session is not None:
            return session
        session = TutorSession(user_id=key, mem=mem)
        snap = _load_from_redis(key)
        if snap:
            _apply_snapshot(session, snap)
        _sessions[key] = session
        return session


def reset_session(user_id: str | int) -> TutorSession:
    key = str(user_id)
    mem = shared_memory()
    with _lock:
        session = TutorSession(user_id=key, mem=mem)
        _sessions[key] = session
        _delete_redis(key)
        persist_session(session)
        return session


def touch_session(session: TutorSession) -> None:
    """Refresh Redis TTL after chat/event mutations."""
    with _lock:
        _sessions[str(session.user_id)] = session
    persist_session(session)
