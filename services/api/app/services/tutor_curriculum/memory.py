"""学情记忆库（SQLite）：等级、易错点、生词与简化间隔复习。

调度为简化版间隔重复（非严格 FSRS-5）。未评分导师活动不写入 App 主 FSRS。
"""

from __future__ import annotations

import sqlite3
import time
from pathlib import Path

_SCHEMA = """
CREATE TABLE IF NOT EXISTS profile (
    user_id TEXT PRIMARY KEY,
    level   TEXT DEFAULT 'A2',
    updated INTEGER
);
CREATE TABLE IF NOT EXISTS errors (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT,
    tag     TEXT,
    count   INTEGER DEFAULT 1,
    last_ts INTEGER
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_errors ON errors(user_id, tag);
CREATE TABLE IF NOT EXISTS words (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id   TEXT,
    word      TEXT,
    meaning   TEXT,
    pos       TEXT,
    stability REAL DEFAULT 1.0,
    due_at    INTEGER,
    reps      INTEGER DEFAULT 0,
    lapses    INTEGER DEFAULT 0,
    UNIQUE(user_id, word)
);
"""


class Memory:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(str(self.path), check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(_SCHEMA)
        self.conn.commit()

    def get_level(self, user_id: str) -> str:
        row = self.conn.execute(
            "SELECT level FROM profile WHERE user_id=?", (user_id,)
        ).fetchone()
        return row["level"] if row else "A2"

    def set_level(self, user_id: str, level: str) -> None:
        self.conn.execute(
            "INSERT INTO profile(user_id, level, updated) VALUES(?,?,?) "
            "ON CONFLICT(user_id) DO UPDATE SET level=excluded.level, updated=excluded.updated",
            (user_id, level, int(time.time())),
        )
        self.conn.commit()

    def add_error(self, user_id: str, tag: str) -> None:
        self.conn.execute(
            "INSERT INTO errors(user_id, tag, count, last_ts) VALUES(?,?,1,?) "
            "ON CONFLICT(user_id, tag) DO UPDATE SET count=count+1, last_ts=excluded.last_ts",
            (user_id, tag, int(time.time())),
        )
        self.conn.commit()

    def top_errors(self, user_id: str, limit: int = 3) -> list:
        rows = self.conn.execute(
            "SELECT tag FROM errors WHERE user_id=? ORDER BY count DESC, last_ts DESC LIMIT ?",
            (user_id, limit),
        ).fetchall()
        return [r["tag"] for r in rows]

    def add_word(self, user_id: str, word: str, meaning: str, pos: str = "") -> None:
        now = int(time.time())
        self.conn.execute(
            "INSERT INTO words(user_id, word, meaning, pos, stability, due_at) "
            "VALUES(?,?,?,?,1.0,?) ON CONFLICT(user_id, word) DO NOTHING",
            (user_id, word, meaning, pos, now + 86400),
        )
        self.conn.commit()

    def due_words(self, user_id: str, limit: int = 20) -> list:
        rows = self.conn.execute(
            "SELECT word FROM words WHERE user_id=? AND due_at<=? ORDER BY due_at LIMIT ?",
            (user_id, int(time.time()), limit),
        ).fetchall()
        return [r["word"] for r in rows]

    def review(self, user_id: str, word: str, rating: str) -> int:
        """rating: hard / mid / easy. Returns next interval in days."""
        row = self.conn.execute(
            "SELECT stability, reps, lapses FROM words WHERE user_id=? AND word=?",
            (user_id, word),
        ).fetchone()
        if not row:
            return 1
        stab = float(row["stability"] or 1.0)
        if rating == "hard":
            stab = max(stab * 0.5, 0.3)
            lapses = row["lapses"] + 1
        elif rating == "easy":
            stab = stab * 2.6
            lapses = row["lapses"]
        else:
            stab = stab * 1.6
            lapses = row["lapses"]
        days = max(1, int(round(stab)))
        self.conn.execute(
            "UPDATE words SET stability=?, due_at=?, reps=reps+1, lapses=? WHERE user_id=? AND word=?",
            (stab, int(time.time()) + days * 86400, lapses, user_id, word),
        )
        self.conn.commit()
        return days

    def close(self) -> None:
        self.conn.close()
