"""Shared vocab novels keyed by (book_id, genre) — ECS disk SQLite only."""

from __future__ import annotations

import json
import sqlite3
import threading
import time
import uuid
from pathlib import Path
from typing import Any

from app.config import settings

_LOCK = threading.RLock()

STATUS_PENDING = "pending"
STATUS_GENERATING = "generating"
STATUS_READY = "ready"
STATUS_FAILED = "failed"
# 人工/自动熔断：不再被 resume 扫描，只能由用户显式重排。
STATUS_PAUSED = "paused"

# Generating jobs with no heartbeat/chapter write for this long are reclaimable.
STALE_GENERATING_SECONDS = 120.0


def _db_path() -> Path:
    root = Path(settings.media_cache_dir).expanduser()
    path = root / "shared_vocab_novels" / "index.sqlite3"
    path.parent.mkdir(parents=True, exist_ok=True)
    return path


def _ensure_columns(conn: sqlite3.Connection, table: str, columns: dict[str, str]) -> None:
    existing = {
        str(r[1])
        for r in conn.execute(f"PRAGMA table_info({table})").fetchall()
    }
    for name, decl in columns.items():
        if name not in existing:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {name} {decl}")


def _ensure_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS shared_novels (
            novel_id TEXT PRIMARY KEY,
            book_id TEXT NOT NULL,
            genre TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            title TEXT NOT NULL DEFAULT '',
            provider TEXT NOT NULL DEFAULT 'deepseek',
            chapter_count INTEGER NOT NULL DEFAULT 0,
            target_chapters INTEGER NOT NULL DEFAULT 6,
            book_title TEXT NOT NULL DEFAULT '',
            last_synopsis TEXT NOT NULL DEFAULT '',
            used_vocab_json TEXT NOT NULL DEFAULT '[]',
            error_message TEXT NOT NULL DEFAULT '',
            created_by_user_id INTEGER,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            UNIQUE (book_id, genre)
        );
        CREATE INDEX IF NOT EXISTS ix_shared_novels_book
            ON shared_novels (book_id, status);
        CREATE TABLE IF NOT EXISTS shared_novel_chapters (
            chapter_id TEXT PRIMARY KEY,
            novel_id TEXT NOT NULL,
            chapter_num INTEGER NOT NULL,
            chapter_title TEXT NOT NULL DEFAULT '',
            highlight TEXT NOT NULL DEFAULT '',
            story_synopsis TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL DEFAULT '',
            vocab_list_json TEXT NOT NULL DEFAULT '[]',
            target_words_json TEXT NOT NULL DEFAULT '[]',
            validation_json TEXT NOT NULL DEFAULT '{}',
            created_at REAL NOT NULL,
            UNIQUE (novel_id, chapter_num)
        );
        CREATE INDEX IF NOT EXISTS ix_shared_chapters_novel
            ON shared_novel_chapters (novel_id, chapter_num);
        """
    )
    _ensure_columns(
        conn,
        "shared_novels",
        {
            "exposure_json": "TEXT NOT NULL DEFAULT '{}'",
            "last_cliffhanger": "TEXT NOT NULL DEFAULT ''",
            "density_tier": "INTEGER NOT NULL DEFAULT 3",
            "plot_structure": "TEXT NOT NULL DEFAULT '常规连载'",
            "known_words_json": "TEXT NOT NULL DEFAULT '[]'",
            "planned_chapters": "INTEGER NOT NULL DEFAULT 6",
            "first_seen_json": "TEXT NOT NULL DEFAULT '{}'",
        },
    )
    _ensure_columns(
        conn,
        "shared_novel_chapters",
        {
            "cliffhanger": "TEXT NOT NULL DEFAULT ''",
        },
    )
    conn.commit()


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(str(_db_path()), check_same_thread=False)
    conn.row_factory = sqlite3.Row
    _ensure_schema(conn)
    return conn


def _json_list(raw: str | None) -> list[Any]:
    try:
        data = json.loads(raw or "[]")
    except json.JSONDecodeError:
        return []
    return data if isinstance(data, list) else []


def _json_dict(raw: str | None) -> dict[str, Any]:
    try:
        data = json.loads(raw or "{}")
    except json.JSONDecodeError:
        return {}
    return data if isinstance(data, dict) else {}


def _row_get(row: sqlite3.Row, key: str, default: Any = None) -> Any:
    try:
        val = row[key]
        return default if val is None else val
    except (IndexError, KeyError):
        return default


def _row_novel(row: sqlite3.Row) -> dict[str, Any]:
    exposure_raw = _json_dict(_row_get(row, "exposure_json", "{}"))
    exposure: dict[str, int] = {}
    for k, v in exposure_raw.items():
        word = str(k).strip().lower()
        if not word:
            continue
        try:
            exposure[word] = int(v)
        except (TypeError, ValueError):
            continue
    first_seen_raw = _json_dict(_row_get(row, "first_seen_json", "{}"))
    first_seen: dict[str, int] = {}
    for k, v in first_seen_raw.items():
        word = str(k).strip().lower()
        if not word:
            continue
        try:
            first_seen[word] = int(v)
        except (TypeError, ValueError):
            continue
    known = [
        str(w).strip().lower()
        for w in _json_list(_row_get(row, "known_words_json", "[]"))
        if str(w).strip()
    ]
    return {
        "novel_id": row["novel_id"],
        "book_id": row["book_id"],
        "genre": row["genre"],
        "status": row["status"] or STATUS_PENDING,
        "title": row["title"] or "",
        "provider": row["provider"] or "deepseek",
        "chapter_count": int(row["chapter_count"] or 0),
        "target_chapters": int(row["target_chapters"] or 6),
        "planned_chapters": int(_row_get(row, "planned_chapters", row["target_chapters"] or 6) or 6),
        "book_title": row["book_title"] or "",
        "last_synopsis": row["last_synopsis"] or "",
        "last_cliffhanger": str(_row_get(row, "last_cliffhanger", "") or ""),
        "used_vocab": [
            str(w).strip().lower()
            for w in _json_list(row["used_vocab_json"])
            if str(w).strip()
        ],
        "exposure": exposure,
        "first_seen": first_seen,
        "known_words": known,
        "density_tier": int(_row_get(row, "density_tier", 3) or 3),
        "plot_structure": str(_row_get(row, "plot_structure", "常规连载") or "常规连载"),
        "error_message": row["error_message"] or "",
        "created_by_user_id": row["created_by_user_id"],
        "created_at": float(row["created_at"] or 0),
        "updated_at": float(row["updated_at"] or 0),
    }


def _row_chapter(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "chapter_id": row["chapter_id"],
        "novel_id": row["novel_id"],
        "chapter_num": int(row["chapter_num"]),
        "chapter_title": row["chapter_title"] or "",
        "highlight": row["highlight"] or "",
        "cliffhanger": str(_row_get(row, "cliffhanger", "") or ""),
        "story_synopsis": row["story_synopsis"] or "",
        "content": row["content"] or "",
        "vocab_list": _json_list(row["vocab_list_json"]),
        "target_words": _json_list(row["target_words_json"]),
        "validation": _json_dict(row["validation_json"]),
        "created_at": float(row["created_at"] or 0),
    }


def get_novel(book_id: str, genre: str) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE book_id=? AND genre=?",
                (book_id, genre),
            ).fetchone()
            return _row_novel(row) if row else None
        finally:
            conn.close()


def get_novel_by_id(novel_id: str) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            return _row_novel(row) if row else None
        finally:
            conn.close()


def list_novels_for_book(book_id: str) -> list[dict[str, Any]]:
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                "SELECT * FROM shared_novels WHERE book_id=? ORDER BY genre",
                (book_id,),
            ).fetchall()
            return [_row_novel(r) for r in rows]
        finally:
            conn.close()


def enqueue_novel(
    *,
    book_id: str,
    genre: str,
    book_title: str = "",
    created_by_user_id: int | None = None,
    target_chapters: int = 6,
    planned_chapters: int | None = None,
    density_tier: int = 3,
    plot_structure: str = "常规连载",
    known_words: list[str] | None = None,
) -> tuple[dict[str, Any], bool]:
    """Return (novel, created_new). Skip create if already pending/generating/ready."""
    existing = get_novel(book_id, genre)
    if existing is not None:
        if existing["status"] in {
            STATUS_PENDING,
            STATUS_GENERATING,
            STATUS_READY,
        }:
            return existing, False
    now = time.time()
    known_json = json.dumps(
        [str(w).strip().lower() for w in (known_words or []) if str(w).strip()],
        ensure_ascii=False,
    )
    planned = max(1, int(planned_chapters or target_chapters or 6))
    batch = max(1, min(12, int(target_chapters or 6)))
    tier = max(1, min(5, int(density_tier or 3)))
    structure = (plot_structure or "常规连载").strip()[:40]
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE book_id=? AND genre=?",
                (book_id, genre),
            ).fetchone()
            if row is not None:
                status = row["status"] or ""
                if status in {STATUS_PENDING, STATUS_GENERATING, STATUS_READY}:
                    return _row_novel(row), False
                conn.execute(
                    """
                    UPDATE shared_novels SET
                        status=?, error_message='', chapter_count=0,
                        last_synopsis='', last_cliffhanger='',
                        used_vocab_json='[]', exposure_json='{}',
                        first_seen_json='{}', known_words_json=?,
                        book_title=?, target_chapters=?, planned_chapters=?,
                        density_tier=?, plot_structure=?,
                        created_by_user_id=COALESCE(?, created_by_user_id),
                        updated_at=?
                    WHERE novel_id=?
                    """,
                    (
                        STATUS_PENDING,
                        known_json,
                        (book_title or row["book_title"] or "")[:160],
                        batch,
                        planned,
                        tier,
                        structure,
                        created_by_user_id,
                        now,
                        row["novel_id"],
                    ),
                )
                conn.execute(
                    "DELETE FROM shared_novel_chapters WHERE novel_id=?",
                    (row["novel_id"],),
                )
                conn.commit()
                refreshed = conn.execute(
                    "SELECT * FROM shared_novels WHERE novel_id=?",
                    (row["novel_id"],),
                ).fetchone()
                assert refreshed is not None
                return _row_novel(refreshed), True

            novel_id = f"SN{uuid.uuid4().hex[:12]}"
            title = f"{(book_title or book_id).strip()} · {genre}"
            conn.execute(
                """
                INSERT INTO shared_novels (
                    novel_id, book_id, genre, status, title, provider,
                    chapter_count, target_chapters, planned_chapters,
                    book_title, last_synopsis, last_cliffhanger,
                    used_vocab_json, exposure_json, first_seen_json,
                    known_words_json, density_tier, plot_structure,
                    error_message, created_by_user_id, created_at, updated_at
                ) VALUES (
                    ?, ?, ?, ?, ?, 'deepseek',
                    0, ?, ?,
                    ?, '', '',
                    '[]', '{}', '{}',
                    ?, ?, ?,
                    '', ?, ?, ?
                )
                """,
                (
                    novel_id,
                    book_id,
                    genre,
                    STATUS_PENDING,
                    title[:200],
                    batch,
                    planned,
                    (book_title or book_id)[:160],
                    known_json,
                    tier,
                    structure,
                    created_by_user_id,
                    now,
                    now,
                ),
            )
            conn.commit()
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            assert row is not None
            return _row_novel(row), True
        finally:
            conn.close()


def touch_generating(novel_id: str) -> None:
    """Heartbeat so active workers are not treated as stale."""
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET updated_at=?
                WHERE novel_id=? AND status=?
                """,
                (now, novel_id, STATUS_GENERATING),
            )
            conn.commit()
        finally:
            conn.close()


def claim_for_generation(
    novel_id: str,
    *,
    stale_after: float = STALE_GENERATING_SECONDS,
    allow_failed: bool = False,
) -> dict[str, Any] | None:
    """Claim pending, or reclaim stale generating. Returns novel or None.

    ``failed`` 只在用户显式重排（allow_failed=True）时才可再次领取，
    避免失败的书被目录轮询无限拉起。
    """
    now = time.time()
    stale_before = now - max(30.0, float(stale_after))
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            if row is None:
                return None
            status = row["status"] or ""
            updated = float(row["updated_at"] or 0)
            if status == STATUS_GENERATING and updated >= stale_before:
                # Another worker is still heartbeating.
                return None
            claimable = {STATUS_PENDING, STATUS_GENERATING}
            if allow_failed:
                claimable.add(STATUS_FAILED)
            if status not in claimable:
                return None
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, error_message='', updated_at=?
                WHERE novel_id=? AND (
                    status IN (?, ?)
                    OR (status=? AND updated_at < ?)
                )
                """,
                (
                    STATUS_GENERATING,
                    now,
                    novel_id,
                    STATUS_PENDING,
                    STATUS_FAILED if allow_failed else STATUS_PENDING,
                    STATUS_GENERATING,
                    stale_before,
                ),
            )
            if conn.total_changes == 0:
                return None
            conn.commit()
            refreshed = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            return _row_novel(refreshed) if refreshed else None
        finally:
            conn.close()


def goal_chapter_count(novel: dict[str, Any]) -> int:
    return max(
        int(novel.get("target_chapters") or 6),
        int(novel.get("planned_chapters") or 0),
        1,
    )


def expand_target_if_needed(
    novel_id: str,
    *,
    target_chapters: int,
    planned_chapters: int | None = None,
    allow_shrink: bool = False,
) -> dict[str, Any] | None:
    """Align novel goal with the current density plan; reopen if more chapters needed."""
    now = time.time()
    goal = max(1, int(target_chapters or 1))
    planned = max(1, int(planned_chapters or goal))
    desired = max(goal, planned)
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            if row is None:
                return None
            current = _row_novel(row)
            have = int(current.get("chapter_count") or 0)
            old_goal = goal_chapter_count(current)
            # Default keeps historical expansion; enqueue corrections may shrink
            # inflated 10× plans back to a one-pass chapter count.
            new_goal = desired if allow_shrink else max(old_goal, desired)
            new_planned = planned if allow_shrink else max(
                int(current.get("planned_chapters") or 0), planned
            )
            if have >= new_goal:
                # Already past (or at) goal — mark ready if still generating.
                if current["status"] in {STATUS_PENDING, STATUS_GENERATING, STATUS_FAILED}:
                    conn.execute(
                        """
                        UPDATE shared_novels
                        SET target_chapters=?,
                            planned_chapters=?,
                            status=?,
                            error_message='',
                            updated_at=?
                        WHERE novel_id=?
                        """,
                        (new_goal, new_planned, STATUS_READY, now, novel_id),
                    )
                    conn.commit()
                    refreshed = conn.execute(
                        "SELECT * FROM shared_novels WHERE novel_id=?",
                        (novel_id,),
                    ).fetchone()
                    return _row_novel(refreshed) if refreshed else current
                if (
                    int(current.get("target_chapters") or 0) == new_goal
                    and int(current.get("planned_chapters") or 0) == new_planned
                ):
                    return current
                conn.execute(
                    """
                    UPDATE shared_novels
                    SET target_chapters=?,
                        planned_chapters=?,
                        updated_at=?
                    WHERE novel_id=?
                    """,
                    (new_goal, new_planned, now, novel_id),
                )
                conn.commit()
                refreshed = conn.execute(
                    "SELECT * FROM shared_novels WHERE novel_id=?",
                    (novel_id,),
                ).fetchone()
                return _row_novel(refreshed) if refreshed else current
            # Reopen ready incomplete (or raise/correct target while pending/generating/failed).
            next_status = current["status"]
            if next_status == STATUS_READY:
                next_status = STATUS_PENDING
            conn.execute(
                """
                UPDATE shared_novels
                SET target_chapters=?,
                    planned_chapters=?,
                    status=?,
                    error_message='',
                    updated_at=?
                WHERE novel_id=?
                """,
                (new_goal, new_planned, next_status, now, novel_id),
            )
            conn.commit()
            refreshed = conn.execute(
                "SELECT * FROM shared_novels WHERE novel_id=?",
                (novel_id,),
            ).fetchone()
            return _row_novel(refreshed) if refreshed else current
        finally:
            conn.close()


def list_resumable_novels(
    *,
    stale_after: float = STALE_GENERATING_SECONDS,
) -> list[dict[str, Any]]:
    """Novels that still need chapters and are pending/failed/stale generating."""
    now = time.time()
    stale_before = now - max(30.0, float(stale_after))
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM shared_novels
                WHERE chapter_count < MAX(target_chapters, planned_chapters)
                  AND (
                    status=?
                    OR (status=? AND updated_at < ?)
                    OR (status=? AND chapter_count < MAX(target_chapters, planned_chapters))
                  )
                ORDER BY updated_at ASC
                """,
                (
                    STATUS_PENDING,
                    STATUS_GENERATING,
                    stale_before,
                    STATUS_READY,
                ),
            ).fetchall()
            # READY incomplete rows need reopen before claim (claim ignores READY).
            out: list[dict[str, Any]] = []
            for r in rows:
                novel = _row_novel(r)
                if novel["status"] == STATUS_READY:
                    expanded = expand_target_if_needed(
                        novel["novel_id"],
                        target_chapters=goal_chapter_count(novel),
                        planned_chapters=int(novel.get("planned_chapters") or 0),
                    )
                    if expanded is not None:
                        novel = expanded
                if novel["status"] in {
                    STATUS_PENDING,
                    STATUS_FAILED,
                    STATUS_GENERATING,
                } and int(novel.get("chapter_count") or 0) < goal_chapter_count(
                    novel
                ):
                    out.append(novel)
            return out
        finally:
            conn.close()


def reopen_for_user(novel_id: str) -> None:
    """用户显式重排：failed/paused 回到 pending，交给生成器。"""
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, error_message='', updated_at=?
                WHERE novel_id=? AND status IN (?, ?)
                """,
                (
                    STATUS_PENDING,
                    now,
                    novel_id,
                    STATUS_FAILED,
                    STATUS_PAUSED,
                ),
            )
            conn.commit()
        finally:
            conn.close()


def mark_paused(novel_id: str, message: str = "") -> None:
    """熔断：停在这里等人工处理，不再被 resume 扫描拉起。"""
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, error_message=?, updated_at=?
                WHERE novel_id=?
                """,
                (STATUS_PAUSED, (message or "")[:500], now, novel_id),
            )
            conn.commit()
        finally:
            conn.close()


def mark_failed(novel_id: str, message: str) -> None:
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, error_message=?, updated_at=?
                WHERE novel_id=?
                """,
                (STATUS_FAILED, (message or "")[:500], now, novel_id),
            )
            conn.commit()
        finally:
            conn.close()


def mark_ready(novel_id: str) -> None:
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, error_message='', updated_at=?
                WHERE novel_id=?
                """,
                (STATUS_READY, now, novel_id),
            )
            conn.commit()
        finally:
            conn.close()


def save_chapter(
    *,
    novel_id: str,
    chapter_num: int,
    chapter_title: str,
    highlight: str,
    story_synopsis: str,
    content: str,
    vocab_list: list[dict[str, Any]],
    target_words: list[dict[str, Any]],
    validation: dict[str, Any],
    used_vocab: list[str],
    exposure: dict[str, int] | None = None,
    first_seen: dict[str, int] | None = None,
    cliffhanger: str = "",
) -> dict[str, Any]:
    now = time.time()
    chapter_id = f"SC{uuid.uuid4().hex[:12]}"
    expo = exposure if isinstance(exposure, dict) else {}
    seen = first_seen if isinstance(first_seen, dict) else {}
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                INSERT INTO shared_novel_chapters (
                    chapter_id, novel_id, chapter_num, chapter_title, highlight,
                    cliffhanger, story_synopsis, content, vocab_list_json,
                    target_words_json, validation_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(novel_id, chapter_num) DO UPDATE SET
                    chapter_title=excluded.chapter_title,
                    highlight=excluded.highlight,
                    cliffhanger=excluded.cliffhanger,
                    story_synopsis=excluded.story_synopsis,
                    content=excluded.content,
                    vocab_list_json=excluded.vocab_list_json,
                    target_words_json=excluded.target_words_json,
                    validation_json=excluded.validation_json,
                    created_at=excluded.created_at
                """,
                (
                    chapter_id,
                    novel_id,
                    chapter_num,
                    chapter_title[:120],
                    (highlight or "")[:200],
                    (cliffhanger or "")[:400],
                    story_synopsis[:800],
                    content,
                    json.dumps(vocab_list, ensure_ascii=False),
                    json.dumps(target_words, ensure_ascii=False),
                    json.dumps(validation, ensure_ascii=False),
                    now,
                ),
            )
            conn.execute(
                """
                UPDATE shared_novels SET
                    chapter_count=?,
                    last_synopsis=?,
                    last_cliffhanger=?,
                    used_vocab_json=?,
                    exposure_json=?,
                    first_seen_json=?,
                    updated_at=?
                WHERE novel_id=?
                """,
                (
                    chapter_num,
                    story_synopsis[:800],
                    (cliffhanger or "")[:400],
                    json.dumps(used_vocab, ensure_ascii=False),
                    json.dumps(expo, ensure_ascii=False),
                    json.dumps(seen, ensure_ascii=False),
                    now,
                    novel_id,
                ),
            )
            conn.commit()
            row = conn.execute(
                """
                SELECT * FROM shared_novel_chapters
                WHERE novel_id=? AND chapter_num=?
                """,
                (novel_id, chapter_num),
            ).fetchone()
            assert row is not None
            return _row_chapter(row)
        finally:
            conn.close()


def list_chapters(novel_id: str) -> list[dict[str, Any]]:
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM shared_novel_chapters
                WHERE novel_id=?
                ORDER BY chapter_num ASC
                """,
                (novel_id,),
            ).fetchall()
            return [_row_chapter(r) for r in rows]
        finally:
            conn.close()


def list_chapters_for_scan(novel_id: str) -> list[dict[str, Any]]:
    """Chapter bodies + gloss lists only (lemma index). Avoids unused validation blobs."""
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT chapter_num, chapter_title, content,
                       vocab_list_json, target_words_json
                FROM shared_novel_chapters
                WHERE novel_id=?
                ORDER BY chapter_num ASC
                """,
                (novel_id,),
            ).fetchall()
            out: list[dict[str, Any]] = []
            for row in rows:
                out.append(
                    {
                        "chapter_num": int(row["chapter_num"]),
                        "chapter_title": row["chapter_title"] or "",
                        "content": row["content"] or "",
                        "vocab_list": _json_list(row["vocab_list_json"]),
                        "target_words": _json_list(row["target_words_json"]),
                    }
                )
            return out
        finally:
            conn.close()


def get_chapter(novel_id: str, chapter_num: int) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                """
                SELECT * FROM shared_novel_chapters
                WHERE novel_id=? AND chapter_num=?
                """,
                (novel_id, chapter_num),
            ).fetchone()
            return _row_chapter(row) if row else None
        finally:
            conn.close()


def list_chapter_summaries(novel_id: str) -> list[dict[str, Any]]:
    """TOC only — never SELECT content (large novels timed out under the global lock)."""
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT chapter_num, chapter_title, highlight, cliffhanger
                FROM shared_novel_chapters
                WHERE novel_id=?
                ORDER BY chapter_num ASC
                """,
                (novel_id,),
            ).fetchall()
            return [
                {
                    "chapter_num": int(row["chapter_num"]),
                    "chapter_title": row["chapter_title"] or "",
                    "highlight": row["highlight"] or "",
                    "cliffhanger": str(_row_get(row, "cliffhanger", "") or ""),
                }
                for row in rows
            ]
        finally:
            conn.close()
