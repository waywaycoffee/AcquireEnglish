"""SQLite persistence for AI-tutor basic lessons (ECS disk only)."""

from __future__ import annotations

import json
import sqlite3
import threading
import time
from pathlib import Path
from typing import Any

from app.config import settings

_LOCK = threading.Lock()


def _db_path() -> Path:
    root = Path(settings.media_cache_dir).expanduser()
    path = root / "basic_lessons" / "index.sqlite3"
    path.parent.mkdir(parents=True, exist_ok=True)
    return path


def _script_dir() -> Path:
    root = Path(settings.media_cache_dir).expanduser()
    path = root / "basic_lessons" / "scripts"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.mkdir(parents=True, exist_ok=True)
    return path


def _ensure_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS basic_lessons (
            lesson_id TEXT PRIMARY KEY,
            user_id INTEGER NOT NULL,
            assign_date TEXT NOT NULL,
            material_type TEXT NOT NULL DEFAULT '',
            material_id TEXT NOT NULL DEFAULT '',
            title TEXT NOT NULL DEFAULT '',
            script_json TEXT NOT NULL,
            scene_list_json TEXT NOT NULL DEFAULT '[]',
            words_json TEXT NOT NULL DEFAULT '[]',
            source TEXT NOT NULL DEFAULT 'deepseek',
            created_at REAL NOT NULL,
            UNIQUE (user_id, assign_date, material_type, material_id)
        );
        CREATE INDEX IF NOT EXISTS ix_basic_lessons_user_day
            ON basic_lessons (user_id, assign_date);
        """
    )
    conn.commit()


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(str(_db_path()), check_same_thread=False)
    conn.row_factory = sqlite3.Row
    _ensure_schema(conn)
    return conn


def script_path_for(lesson_id: str) -> Path:
    sid = (lesson_id or "").strip()
    return _script_dir() / f"{sid}.json"


def save_lesson(
    *,
    lesson_id: str,
    user_id: int,
    assign_date: str,
    material_type: str,
    material_id: str,
    title: str,
    script: dict[str, Any],
    scene_list: list[dict[str, Any]],
    words: list[str],
    source: str,
) -> dict[str, Any]:
    now = time.time()
    script_json = json.dumps(script, ensure_ascii=False)
    scene_json = json.dumps(scene_list, ensure_ascii=False)
    words_json = json.dumps(list(words), ensure_ascii=False)
    with _LOCK:
        path = script_path_for(lesson_id)
        path.write_text(script_json, encoding="utf-8")
        conn = _connect()
        try:
            conn.execute(
                """
                INSERT INTO basic_lessons (
                    lesson_id, user_id, assign_date, material_type, material_id,
                    title, script_json, scene_list_json, words_json, source, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id, assign_date, material_type, material_id) DO UPDATE SET
                    lesson_id=excluded.lesson_id,
                    title=excluded.title,
                    script_json=excluded.script_json,
                    scene_list_json=excluded.scene_list_json,
                    words_json=excluded.words_json,
                    source=excluded.source,
                    created_at=excluded.created_at
                """,
                (
                    lesson_id,
                    int(user_id),
                    assign_date,
                    material_type,
                    material_id,
                    title,
                    script_json,
                    scene_json,
                    words_json,
                    source,
                    now,
                ),
            )
            conn.commit()
        finally:
            conn.close()
    # Bake the persona voice ahead of study time so the lesson never opens
    # with device TTS. Best effort: a failure leaves the live path untouched.
    try:
        from app.services.dh_voice_bake import schedule as _schedule_bake

        _schedule_bake(path)
    except Exception:  # noqa: BLE001 — baking must never break saving
        pass
    return get_lesson(lesson_id) or {
        "lesson_id": lesson_id,
        "user_id": user_id,
        "assign_date": assign_date,
        "material_type": material_type,
        "material_id": material_id,
        "title": title,
        "script": script,
        "scene_list": scene_list,
        "words": words,
        "source": source,
        "created_at": now,
    }


def _row_to_dict(row: sqlite3.Row) -> dict[str, Any]:
    script = json.loads(row["script_json"] or "{}")
    scenes = json.loads(row["scene_list_json"] or "[]")
    words = json.loads(row["words_json"] or "[]")
    return {
        "lesson_id": row["lesson_id"],
        "user_id": int(row["user_id"]),
        "assign_date": row["assign_date"],
        "material_type": row["material_type"],
        "material_id": row["material_id"],
        "title": row["title"],
        "script": script if isinstance(script, dict) else {},
        "scene_list": scenes if isinstance(scenes, list) else [],
        "words": words if isinstance(words, list) else [],
        "source": row["source"],
        "created_at": float(row["created_at"] or 0),
    }


def get_lesson(lesson_id: str) -> dict[str, Any] | None:
    sid = (lesson_id or "").strip()
    if not sid:
        return None
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM basic_lessons WHERE lesson_id = ?",
                (sid,),
            ).fetchone()
        finally:
            conn.close()
    if row is None:
        # Fallback: script file only (e.g. after DB wipe).
        path = script_path_for(sid)
        if path.is_file():
            try:
                script = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                return None
            if isinstance(script, dict):
                return {
                    "lesson_id": sid,
                    "user_id": 0,
                    "assign_date": "",
                    "material_type": str(script.get("material_type") or ""),
                    "material_id": str(script.get("material_id") or ""),
                    "title": str(script.get("title") or ""),
                    "script": script,
                    "scene_list": script.get("scene_list") or [],
                    "words": script.get("target_words") or [],
                    "source": str(script.get("source") or "file"),
                    "created_at": path.stat().st_mtime,
                }
        return None
    return _row_to_dict(row)


def get_today_lesson(
    *,
    user_id: int,
    assign_date: str,
    material_type: str = "",
    material_id: str = "",
) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            if material_type and material_id:
                row = conn.execute(
                    """
                    SELECT * FROM basic_lessons
                    WHERE user_id = ? AND assign_date = ?
                      AND material_type = ? AND material_id = ?
                    """,
                    (int(user_id), assign_date, material_type, material_id),
                ).fetchone()
            else:
                row = conn.execute(
                    """
                    SELECT * FROM basic_lessons
                    WHERE user_id = ? AND assign_date = ?
                    ORDER BY created_at DESC
                    LIMIT 1
                    """,
                    (int(user_id), assign_date),
                ).fetchone()
        finally:
            conn.close()
    return _row_to_dict(row) if row else None


def load_script_by_id(script_id: str) -> dict[str, Any] | None:
    """Used by digital_human_scripts.load_script fallback."""
    lesson = get_lesson(script_id)
    if lesson is None:
        return None
    script = lesson.get("script")
    return script if isinstance(script, dict) else None


def update_script_json(lesson_id: str, script: dict[str, Any]) -> bool:
    """Refresh the DB copy of a script (baked audio lives in the json)."""
    sid = (lesson_id or "").strip()
    if not sid:
        return False
    payload = json.dumps(script, ensure_ascii=False)
    with _LOCK:
        conn = _connect()
        try:
            cur = conn.execute(
                "UPDATE basic_lessons SET script_json = ? WHERE lesson_id = ?",
                (payload, sid),
            )
            conn.commit()
            return bool(cur.rowcount)
        finally:
            conn.close()
