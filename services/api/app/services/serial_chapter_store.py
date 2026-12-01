"""SQLite snapshots + chapters for 词书固定单词连载漫剧 (ECS disk only)."""

from __future__ import annotations

import json
import re
import sqlite3
import threading
import time
import uuid
from pathlib import Path
from typing import Any

from app.config import settings
from app.services.vocab_sense_policy import sense_override_key

_LOCK = threading.Lock()


def _db_path() -> Path:
    root = Path(settings.media_cache_dir).expanduser()
    path = root / "serial_chapters" / "index.sqlite3"
    path.parent.mkdir(parents=True, exist_ok=True)
    return path


def _ensure_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS story_snapshots (
            story_id TEXT PRIMARY KEY,
            user_id INTEGER NOT NULL,
            book_id TEXT NOT NULL,
            story_title TEXT NOT NULL DEFAULT '',
            genre TEXT NOT NULL DEFAULT '校园成长',
            characters_json TEXT NOT NULL DEFAULT '[]',
            main_plot TEXT NOT NULL DEFAULT '',
            last_chapter_synopsis TEXT NOT NULL DEFAULT '',
            used_vocab_json TEXT NOT NULL DEFAULT '[]',
            chapter_count INTEGER NOT NULL DEFAULT 0,
            level_key TEXT NOT NULL DEFAULT 'zhongkao',
            updated_at REAL NOT NULL
        );
        CREATE UNIQUE INDEX IF NOT EXISTS ux_story_user_book
            ON story_snapshots (user_id, book_id);
        CREATE TABLE IF NOT EXISTS chapters (
            chapter_id TEXT PRIMARY KEY,
            story_id TEXT NOT NULL,
            user_id INTEGER NOT NULL,
            book_id TEXT NOT NULL,
            chapter_num INTEGER NOT NULL,
            assign_date TEXT NOT NULL,
            chapter_title TEXT NOT NULL DEFAULT '',
            story_synopsis TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL DEFAULT '',
            en_script TEXT NOT NULL DEFAULT '',
            srt_subtitle_json TEXT NOT NULL DEFAULT '[]',
            vocab_list_json TEXT NOT NULL DEFAULT '[]',
            target_words_json TEXT NOT NULL DEFAULT '[]',
            validation_json TEXT NOT NULL DEFAULT '{}',
            created_at REAL NOT NULL,
            UNIQUE (user_id, book_id, assign_date)
        );
        CREATE INDEX IF NOT EXISTS ix_chapters_story
            ON chapters (story_id, chapter_num);
        CREATE TABLE IF NOT EXISTS gloss_overrides (
            override_key TEXT PRIMARY KEY,
            book_id TEXT NOT NULL,
            chapter_num INTEGER NOT NULL,
            lemma TEXT NOT NULL,
            sentence_id TEXT NOT NULL DEFAULT '*',
            meaning TEXT NOT NULL,
            sense_freq_rank INTEGER NOT NULL DEFAULT 1,
            note TEXT NOT NULL DEFAULT '',
            updated_by INTEGER NOT NULL DEFAULT 0,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS ix_gloss_overrides_chapter
            ON gloss_overrides (book_id, chapter_num);
        """
    )
    conn.commit()


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(str(_db_path()), check_same_thread=False)
    conn.row_factory = sqlite3.Row
    _ensure_schema(conn)
    return conn


_DEFAULT_CHARACTERS = [
    {"name": "许知遥", "role": "主角", "persona": "认真，喜欢参加社团活动"},
    {"name": "程野", "role": "同学", "persona": "话不多，常待在窗台边"},
]


def get_or_create_snapshot(
    *,
    user_id: int,
    book_id: str,
    level_key: str = "zhongkao",
    book_title: str = "",
) -> dict[str, Any]:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                "SELECT * FROM story_snapshots WHERE user_id=? AND book_id=?",
                (user_id, book_id),
            ).fetchone()
            if row is not None:
                return _row_to_snapshot(row)
            story_id = f"SC{uuid.uuid4().hex[:10]}"
            title = (book_title or book_id).strip() or "词书漫剧"
            now = time.time()
            conn.execute(
                """
                INSERT INTO story_snapshots (
                    story_id, user_id, book_id, story_title, genre,
                    characters_json, main_plot, last_chapter_synopsis,
                    used_vocab_json, chapter_count, level_key, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                """,
                (
                    story_id,
                    user_id,
                    book_id,
                    f"{title} · 校园活动室",
                    "校园成长",
                    json.dumps(_DEFAULT_CHARACTERS, ensure_ascii=False),
                    "两人围绕活动室申请被划掉一事展开调查",
                    "",
                    "[]",
                    level_key,
                    now,
                ),
            )
            conn.commit()
            row = conn.execute(
                "SELECT * FROM story_snapshots WHERE story_id=?",
                (story_id,),
            ).fetchone()
            assert row is not None
            return _row_to_snapshot(row)
        finally:
            conn.close()


def _row_to_snapshot(row: sqlite3.Row) -> dict[str, Any]:
    characters = json.loads(row["characters_json"] or "[]")
    used = json.loads(row["used_vocab_json"] or "[]")
    return {
        "story_id": row["story_id"],
        "user_id": int(row["user_id"]),
        "book_id": row["book_id"],
        "story_title": row["story_title"] or "",
        "genre": row["genre"] or "校园成长",
        "characters": characters if isinstance(characters, list) else [],
        "main_plot": row["main_plot"] or "",
        "last_chapter_synopsis": row["last_chapter_synopsis"] or "",
        "used_vocab": [str(w).lower() for w in used if str(w).strip()],
        "chapter_count": int(row["chapter_count"] or 0),
        "level_key": row["level_key"] or "zhongkao",
    }


def get_chapter_for_date(
    *, user_id: int, book_id: str, assign_date: str
) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                """
                SELECT * FROM chapters
                WHERE user_id=? AND book_id=? AND assign_date=?
                """,
                (user_id, book_id, assign_date),
            ).fetchone()
            return _row_to_chapter(row) if row else None
        finally:
            conn.close()


def get_latest_chapter(*, user_id: int, book_id: str) -> dict[str, Any] | None:
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                """
                SELECT * FROM chapters
                WHERE user_id=? AND book_id=?
                ORDER BY chapter_num DESC LIMIT 1
                """,
                (user_id, book_id),
            ).fetchone()
            return _row_to_chapter(row) if row else None
        finally:
            conn.close()


def save_chapter(
    *,
    snapshot: dict[str, Any],
    assign_date: str,
    chapter_title: str,
    story_synopsis: str,
    content: str,
    en_script: str,
    srt_subtitle: Any,
    vocab_list: list[dict[str, str]],
    target_words: list[dict[str, str]],
    validation: dict[str, Any],
    replace_existing: bool = False,
) -> dict[str, Any]:
    now = time.time()
    new_used = list(snapshot.get("used_vocab") or [])
    for item in target_words:
        w = str(item.get("word") or "").strip().lower()
        if w and w not in new_used:
            new_used.append(w)

    with _LOCK:
        conn = _connect()
        try:
            existing = conn.execute(
                """
                SELECT chapter_id, chapter_num FROM chapters
                WHERE user_id=? AND book_id=? AND assign_date=?
                """,
                (snapshot["user_id"], snapshot["book_id"], assign_date),
            ).fetchone()
            if existing is not None and not replace_existing:
                row = conn.execute(
                    "SELECT * FROM chapters WHERE chapter_id=?",
                    (existing["chapter_id"],),
                ).fetchone()
                assert row is not None
                return _row_to_chapter(row)

            if existing is not None:
                chapter_id = existing["chapter_id"]
                chapter_num = int(existing["chapter_num"])
                bump_count = int(snapshot["chapter_count"])
            else:
                chapter_id = f"CH{uuid.uuid4().hex[:12]}"
                chapter_num = int(snapshot["chapter_count"]) + 1
                bump_count = chapter_num

            conn.execute(
                """
                INSERT INTO chapters (
                    chapter_id, story_id, user_id, book_id, chapter_num,
                    assign_date, chapter_title, story_synopsis, content,
                    en_script, srt_subtitle_json, vocab_list_json,
                    target_words_json, validation_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id, book_id, assign_date) DO UPDATE SET
                    chapter_title=excluded.chapter_title,
                    story_synopsis=excluded.story_synopsis,
                    content=excluded.content,
                    en_script=excluded.en_script,
                    srt_subtitle_json=excluded.srt_subtitle_json,
                    vocab_list_json=excluded.vocab_list_json,
                    target_words_json=excluded.target_words_json,
                    validation_json=excluded.validation_json,
                    created_at=excluded.created_at
                """,
                (
                    chapter_id,
                    snapshot["story_id"],
                    snapshot["user_id"],
                    snapshot["book_id"],
                    chapter_num,
                    assign_date,
                    chapter_title[:120],
                    story_synopsis[:800],
                    content,
                    en_script or "",
                    json.dumps(
                        srt_subtitle if srt_subtitle is not None else [],
                        ensure_ascii=False,
                    ),
                    json.dumps(vocab_list, ensure_ascii=False),
                    json.dumps(target_words, ensure_ascii=False),
                    json.dumps(validation, ensure_ascii=False),
                    now,
                ),
            )
            conn.execute(
                """
                UPDATE story_snapshots SET
                    last_chapter_synopsis=?,
                    used_vocab_json=?,
                    chapter_count=?,
                    updated_at=?
                WHERE story_id=?
                """,
                (
                    story_synopsis[:800],
                    json.dumps(new_used, ensure_ascii=False),
                    max(bump_count, int(snapshot["chapter_count"])),
                    now,
                    snapshot["story_id"],
                ),
            )
            conn.commit()
            row = conn.execute(
                "SELECT * FROM chapters WHERE chapter_id=?",
                (chapter_id,),
            ).fetchone()
            assert row is not None
            return _row_to_chapter(row)
        finally:
            conn.close()


def _row_to_chapter(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "chapter_id": row["chapter_id"],
        "story_id": row["story_id"],
        "user_id": int(row["user_id"]),
        "book_id": row["book_id"],
        "chapter_num": int(row["chapter_num"]),
        "assign_date": row["assign_date"],
        "chapter_title": row["chapter_title"] or "",
        "story_synopsis": row["story_synopsis"] or "",
        "content": row["content"] or "",
        "en_script": row["en_script"] or "",
        "srt_subtitle": json.loads(row["srt_subtitle_json"] or "[]"),
        "vocab_list": json.loads(row["vocab_list_json"] or "[]"),
        "target_words": json.loads(row["target_words_json"] or "[]"),
        "validation": json.loads(row["validation_json"] or "{}"),
        "created_at": float(row["created_at"] or 0),
    }


def upsert_gloss_override(
    *,
    book_id: str,
    chapter_num: int,
    lemma: str,
    meaning: str,
    sentence_id: str = "*",
    sense_freq_rank: int = 1,
    note: str = "",
    updated_by: int = 0,
) -> dict[str, Any]:
    """Manual sense override for a chapter (or single sentence_id)."""
    lemma_n = re.sub(r"[^a-z'-]+", "", (lemma or "").strip().lower())
    if len(lemma_n) < 2:
        raise ValueError("lemma required")
    meaning_n = (meaning or "").strip()[:120]
    if not meaning_n:
        raise ValueError("meaning required")
    key = sense_override_key(
        book_id=book_id,
        chapter_num=chapter_num,
        lemma=lemma_n,
        sentence_id=sentence_id,
    )
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            conn.execute(
                """
                INSERT INTO gloss_overrides (
                    override_key, book_id, chapter_num, lemma, sentence_id,
                    meaning, sense_freq_rank, note, updated_by, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(override_key) DO UPDATE SET
                    meaning=excluded.meaning,
                    sense_freq_rank=excluded.sense_freq_rank,
                    note=excluded.note,
                    updated_by=excluded.updated_by,
                    updated_at=excluded.updated_at
                """,
                (
                    key,
                    (book_id or "").strip(),
                    int(chapter_num),
                    lemma_n,
                    (sentence_id or "*").strip() or "*",
                    meaning_n,
                    max(1, int(sense_freq_rank or 1)),
                    (note or "").strip()[:200],
                    int(updated_by or 0),
                    now,
                ),
            )
            conn.commit()
            row = conn.execute(
                "SELECT * FROM gloss_overrides WHERE override_key=?",
                (key,),
            ).fetchone()
            assert row is not None
            return dict(row)
        finally:
            conn.close()


def list_gloss_overrides(*, book_id: str, chapter_num: int) -> list[dict[str, Any]]:
    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM gloss_overrides
                WHERE book_id=? AND chapter_num=?
                ORDER BY lemma, sentence_id
                """,
                ((book_id or "").strip(), int(chapter_num)),
            ).fetchall()
            return [dict(r) for r in rows]
        finally:
            conn.close()


def apply_gloss_overrides_to_chapter(chapter: dict[str, Any]) -> dict[str, Any]:
    """Rewrite vocab_list + inline glosses using chapter-level overrides."""
    overrides = list_gloss_overrides(
        book_id=str(chapter.get("book_id") or ""),
        chapter_num=int(chapter.get("chapter_num") or 0),
    )
    if not overrides:
        return chapter
    # Chapter-wide ("*") first; sentence-specific keys reserved for later UI.
    by_lemma: dict[str, str] = {}
    for item in overrides:
        lemma = str(item.get("lemma") or "").strip().lower()
        meaning = str(item.get("meaning") or "").strip()
        sid = str(item.get("sentence_id") or "*").strip() or "*"
        if not lemma or not meaning:
            continue
        if sid == "*" or lemma not in by_lemma:
            by_lemma[lemma] = meaning

    if not by_lemma:
        return chapter

    out = dict(chapter)
    vocab = []
    for item in list(chapter.get("vocab_list") or []):
        if not isinstance(item, dict):
            continue
        row = dict(item)
        w = str(row.get("word") or "").strip().lower()
        if w in by_lemma:
            row["meaning"] = by_lemma[w]
            row["sense_override"] = True
        vocab.append(row)
    out["vocab_list"] = vocab

    content = str(chapter.get("content") or "")
    for lemma, meaning in by_lemma.items():
        content = re.sub(
            rf"(\*\*{re.escape(lemma)}\*\*)\s*\([^)]*\)",
            rf"\1 ({meaning})",
            content,
            flags=re.IGNORECASE,
        )
        content = re.sub(
            rf"【\s*({re.escape(lemma)})\s+[^】]+?】",
            rf"【\1 {meaning}】",
            content,
            flags=re.IGNORECASE,
        )
    out["content"] = content
    out["gloss_overrides"] = overrides
    return out
