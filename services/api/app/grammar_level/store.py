"""进度存储：单用户多设备以服务端为准，SQLite 起步，字段与 engine 的 progress 结构一致。

表设计刻意扁平：
- level_progress 是 engine 唯一依赖的读模型（best_stars / viewed / attempted）；
- attempt_log 留每次作答，用于后续算首答正确率、调 max_avg_stars；
- review_items 存错题到期日，接 FSRS 时只换调度，不动表结构。

所有写操作单事务，避免并发提交把 best_stars 覆盖小。
"""
from __future__ import annotations

import json
import sqlite3
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any

DEFAULT_INTERVALS = [1, 3, 7, 14]


SCHEMA = """
CREATE TABLE IF NOT EXISTS level_progress (
    user_id    TEXT NOT NULL,
    level_id   TEXT NOT NULL,
    best_stars INTEGER NOT NULL DEFAULT 0,
    attempts   INTEGER NOT NULL DEFAULT 0,
    viewed     INTEGER NOT NULL DEFAULT 0,
    attempted  INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (user_id, level_id)
);
CREATE TABLE IF NOT EXISTS attempt_log (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id    TEXT NOT NULL,
    level_id   TEXT NOT NULL,
    stars      INTEGER NOT NULL,
    passed     INTEGER NOT NULL,
    accuracy   REAL NOT NULL,
    wrong      INTEGER NOT NULL,
    total      INTEGER NOT NULL,
    hints      INTEGER NOT NULL DEFAULT 0,
    duration_s INTEGER NOT NULL DEFAULT 0,
    detail     TEXT,
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_attempt_user_level ON attempt_log(user_id, level_id, id DESC);
CREATE TABLE IF NOT EXISTS review_items (
    user_id    TEXT NOT NULL,
    item_id    TEXT NOT NULL,
    point_id   TEXT NOT NULL,
    wrong_count INTEGER NOT NULL DEFAULT 1,
    due_on     TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (user_id, item_id)
);
CREATE INDEX IF NOT EXISTS idx_review_due ON review_items(user_id, due_on);
"""


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


class ProgressStore:
    def __init__(self, db_path: str | Path) -> None:
        self.path = Path(db_path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self._conn() as c:
            c.executescript(SCHEMA)

    def _conn(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.path, timeout=8)
        conn.row_factory = sqlite3.Row
        return conn

    # ---------- 读 ----------

    def progress(self, user_id: str) -> dict[str, Any]:
        """engine 需要的 progress 结构：{"levels": {level_id: {...}}}。"""
        with self._conn() as c:
            rows = c.execute(
                "SELECT level_id, best_stars, attempted, viewed FROM level_progress WHERE user_id=?",
                (user_id,),
            ).fetchall()
        levels = {
            r["level_id"]: {
                "best_stars": r["best_stars"],
                "attempted": bool(r["attempted"]),
                "viewed": bool(r["viewed"]),
            }
            for r in rows
        }
        return {"levels": levels}

    def last_attempt(self, user_id: str, level_id: str) -> dict[str, Any] | None:
        with self._conn() as c:
            r = c.execute(
                "SELECT * FROM attempt_log WHERE user_id=? AND level_id=? ORDER BY id DESC LIMIT 1",
                (user_id, level_id),
            ).fetchone()
        return dict(r) if r else None

    def due_review(self, user_id: str, limit: int = 10, on: date | None = None) -> list[dict]:
        on = on or datetime.now().date()
        with self._conn() as c:
            rows = c.execute(
                "SELECT item_id, point_id, wrong_count, due_on FROM review_items "
                "WHERE user_id=? AND due_on<=? ORDER BY due_on, wrong_count DESC LIMIT ?",
                (user_id, on.isoformat(), limit),
            ).fetchall()
        return [dict(r) for r in rows]

    # ---------- 写 ----------

    def mark_viewed(self, user_id: str, level_id: str) -> None:
        with self._conn() as c:
            c.execute(
                """INSERT INTO level_progress(user_id, level_id, viewed, updated_at)
                   VALUES(?,?,1,?)
                   ON CONFLICT(user_id, level_id) DO UPDATE SET
                     viewed=1, updated_at=excluded.updated_at""",
                (user_id, level_id, _now()),
            )

    def record(
        self,
        user_id: str,
        level_id: str,
        *,
        stars: int,
        passed: bool,
        accuracy: float,
        wrong: int,
        total: int,
        hints: int,
        duration_s: int,
        detail: dict | None = None,
        intervals: list[int] | None = None,
        wrong_item_ids: list[str] | None = None,
        point_id: str | None = None,
    ) -> int:
        """一次提交：更新 best_stars（只升不降）+ 记流水 + 错题排期。返回 best_stars。"""
        intervals = intervals or DEFAULT_INTERVALS
        now = _now()
        with self._conn() as c:
            row = c.execute(
                "SELECT best_stars FROM level_progress WHERE user_id=? AND level_id=?",
                (user_id, level_id),
            ).fetchone()
            best = max(int(row["best_stars"]) if row else 0, stars)
            c.execute(
                """INSERT INTO level_progress(user_id, level_id, best_stars, attempts, attempted, updated_at)
                   VALUES(?,?,?,1,1,?)
                   ON CONFLICT(user_id, level_id) DO UPDATE SET
                     best_stars=MAX(level_progress.best_stars, excluded.best_stars),
                     attempts=level_progress.attempts+1,
                     attempted=1,
                     updated_at=excluded.updated_at""",
                (user_id, level_id, best, now),
            )
            c.execute(
                """INSERT INTO attempt_log(user_id, level_id, stars, passed, accuracy, wrong, total,
                                            hints, duration_s, detail, created_at)
                   VALUES(?,?,?,?,?,?,?,?,?,?,?)""",
                (user_id, level_id, stars, int(passed), accuracy, wrong, total,
                 hints, duration_s, json.dumps(detail or {}, ensure_ascii=False), now),
            )
            if point_id:
                for item_id in wrong_item_ids or []:
                    prev = c.execute(
                        "SELECT wrong_count FROM review_items WHERE user_id=? AND item_id=?",
                        (user_id, item_id),
                    ).fetchone()
                    n = (int(prev["wrong_count"]) if prev else 0) + 1
                    gap = intervals[min(n - 1, len(intervals) - 1)]
                    due = (datetime.now().date() + timedelta(days=gap)).isoformat()
                    c.execute(
                        """INSERT INTO review_items(user_id, item_id, point_id, wrong_count, due_on, updated_at)
                           VALUES(?,?,?,?,?,?)
                           ON CONFLICT(user_id, item_id) DO UPDATE SET
                             wrong_count=excluded.wrong_count,
                             due_on=excluded.due_on,
                             updated_at=excluded.updated_at""",
                        (user_id, item_id, point_id, n, due, now),
                    )
            # 答对则把该题移出复习池（下次再错重新排期）
            if wrong_item_ids is not None:
                correct_ids = detail.get("correct_item_ids", []) if detail else []
                for item_id in correct_ids:
                    c.execute(
                        "DELETE FROM review_items WHERE user_id=? AND item_id=?",
                        (user_id, item_id),
                    )
        return best

    def clear_user(self, user_id: str) -> None:
        with self._conn() as c:
            for table in ("level_progress", "attempt_log", "review_items"):
                c.execute(f"DELETE FROM {table} WHERE user_id=?", (user_id,))
