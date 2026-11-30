"""In-process curriculum sessions keyed by authenticated user id.

TODO(P3+): optional Redis session persistence for multi-worker ECS.
"""

from __future__ import annotations

import threading
from pathlib import Path
from typing import Dict

from app.config import settings

from .fsm import TutorSession
from .memory import Memory

_lock = threading.RLock()
_sessions: Dict[str, TutorSession] = {}
_memory: Memory | None = None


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


def get_or_create_session(user_id: str | int) -> TutorSession:
    key = str(user_id)
    mem = shared_memory()
    with _lock:
        session = _sessions.get(key)
        if session is None:
            session = TutorSession(user_id=key, mem=mem)
            _sessions[key] = session
        return session


def reset_session(user_id: str | int) -> TutorSession:
    key = str(user_id)
    mem = shared_memory()
    with _lock:
        session = TutorSession(user_id=key, mem=mem)
        _sessions[key] = session
        return session
