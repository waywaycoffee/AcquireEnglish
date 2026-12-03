"""SQLite-backed word → film/teaching clip index (PRD: 单词卡影视语境片段).

Internal/MVP uses a seeded teaching corpus + optional cleared rows.
Formal ES can replace the lookup without changing the HTTP contract.

``video_url`` in seeds may be:
- empty → client static subtitle degrade
- absolute ``http(s)://…`` → returned as-is
- media-cache relative (e.g. ``misc/word_clips/teach_apple_01.mp4``) → resolved
  to OSS signed/public URL (or ``MEDIA_PUBLIC_BASE``) at search time

Never ship clip binaries in the APK; see ``docs/WORD_CLIP_MEDIA.md``.
"""

from __future__ import annotations

import json
import re
import sqlite3
import threading
import time
from pathlib import Path
from typing import Any

from app.config import settings

_LOCK = threading.Lock()
_WORD_RE = re.compile(r"[a-zA-Z']+")

def _clip_rel(video_id: str) -> str:
    """OSS / media-cache relative path for a teaching clip (never APK assets)."""
    return f"misc/word_clips/{video_id}.mp4"


# Teaching short scenes (license cleared). Relative video_url → resolved at search.
# Binaries are self-made teaching cards (burn-in sentence), not third-party film.
_SEED: list[dict[str, Any]] = [
    {
        "video_id": "teach_weekend_01",
        "video_title": "教学短片 · Weekend Plans",
        "video_url": _clip_rel("teach_weekend_01"),
        "sentence_text": "I usually get up at eight on weekends.",
        "prev_text": "Do you have any plans for the weekend?",
        "next_text": "Sometimes I go hiking with my friends.",
        "start_ts": 2.0,
        "end_ts": 8.0,
        "level": "初中",
        "cefr": "A2",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_weekend_01",
        "video_title": "教学短片 · Weekend Plans",
        "video_url": _clip_rel("teach_weekend_01"),
        "sentence_text": "Sometimes I watch English movies at home.",
        "prev_text": "I usually get up at eight on weekends.",
        "next_text": "I like relaxing on weekends.",
        "start_ts": 3.0,
        "end_ts": 9.0,
        "level": "初中",
        "cefr": "A2",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_school_01",
        "video_title": "教学短片 · At School",
        "video_url": _clip_rel("teach_school_01"),
        "sentence_text": "My friend and I walk to school every morning.",
        "prev_text": "The alarm rings at seven.",
        "next_text": "We talk about our favorite subjects.",
        "start_ts": 1.0,
        "end_ts": 7.0,
        "level": "小学",
        "cefr": "A1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_school_01",
        "video_title": "教学短片 · At School",
        "video_url": _clip_rel("teach_school_01"),
        "sentence_text": "The teacher asks us to open our books.",
        "prev_text": "Class begins at eight thirty.",
        "next_text": "Today we learn new English words.",
        "start_ts": 4.0,
        "end_ts": 10.0,
        "level": "小学",
        "cefr": "A1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_apple_01",
        "video_title": "教学短片 · Fruit Market",
        "video_url": _clip_rel("teach_apple_01"),
        "sentence_text": "She picks a red apple from the basket.",
        "prev_text": "The market is busy this morning.",
        "next_text": "It looks fresh and sweet.",
        "start_ts": 5.0,
        "end_ts": 11.0,
        "level": "小学",
        "cefr": "A1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_travel_01",
        "video_title": "教学短片 · Travel Talk",
        "video_url": _clip_rel("teach_travel_01"),
        "sentence_text": "We look forward to visiting the museum tomorrow.",
        "prev_text": "Our tickets are ready.",
        "next_text": "Please take care of your passport.",
        "start_ts": 2.5,
        "end_ts": 8.5,
        "level": "高中",
        "cefr": "B1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_travel_01",
        "video_title": "教学短片 · Travel Talk",
        "video_url": _clip_rel("teach_travel_01"),
        "sentence_text": "Please take care of your passport.",
        "prev_text": "We look forward to visiting the museum tomorrow.",
        "next_text": "The hotel is near the station.",
        "start_ts": 3.5,
        "end_ts": 9.5,
        "level": "高中",
        "cefr": "B1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_pet_01",
        "video_title": "教学短片 · Daily Habits",
        "video_url": _clip_rel("teach_pet_01"),
        "sentence_text": "I relax myself by listening to soft music.",
        "prev_text": "After a long day I need a break.",
        "next_text": "Then I go to bed early.",
        "start_ts": 1.5,
        "end_ts": 7.5,
        "level": "PET",
        "cefr": "B1",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_ielts_01",
        "video_title": "教学短片 · Opinion Practice",
        "video_url": _clip_rel("teach_ielts_01"),
        "sentence_text": "In my opinion, reading every day builds vocabulary.",
        "prev_text": "People learn languages in different ways.",
        "next_text": "Practice makes progress more visible.",
        "start_ts": 2.0,
        "end_ts": 8.0,
        "level": "雅思",
        "cefr": "B2",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    {
        "video_id": "teach_happy_01",
        "video_title": "教学短片 · Feelings",
        "video_url": _clip_rel("teach_happy_01"),
        "sentence_text": "I feel happy when I finish my homework early.",
        "prev_text": "Today the exercises were not hard.",
        "next_text": "My parents smile at me.",
        "start_ts": 4.0,
        "end_ts": 10.0,
        "level": "初中",
        "cefr": "A2",
        "license_status": "cleared",
        "source_type": "teaching_clip",
    },
    # Blocked-only row so COPYRIGHT_BLOCKED can surface (never returned as hit).
    {
        "video_id": "film_blocked_demo",
        "video_title": "未授权影视样例（不对外）",
        "video_url": "",
        "sentence_text": "The xenograft procedure was carefully monitored.",
        "prev_text": "",
        "next_text": "",
        "start_ts": 0.0,
        "end_ts": 6.0,
        "level": "雅思",
        "cefr": "C1",
        "license_status": "blocked",
        "source_type": "licensed_clip",
    },
]


def _resolve_video_url(raw: str) -> str:
    """Turn seed relative paths into streamable absolute URLs."""
    text = (raw or "").strip()
    if not text:
        return ""
    if text.startswith("http://") or text.startswith("https://"):
        return text
    rel = text.lstrip("/")
    try:
        from app.services import content_media as cm
        from app.services import oss_storage

        parts = rel.split("/", 1)
        if len(parts) == 2 and parts[0] in cm.ALLOWED_NAMESPACES:
            return cm.public_url(parts[0], parts[1])
        oss_url = oss_storage.public_url_for_relative(rel)
        if oss_url:
            return oss_url
    except Exception:  # noqa: BLE001
        pass
    base = (getattr(settings, "media_public_base", None) or "").rstrip("/")
    if base:
        return f"{base}/media/{rel}"
    return f"/media/{rel}"


def _db_path() -> Path:
    root = Path(getattr(settings, "media_cache_dir", "") or "media")
    path = root / "word_clips" / "index.sqlite3"
    path.parent.mkdir(parents=True, exist_ok=True)
    return path


def _tokens(text: str) -> list[str]:
    return [m.group(0).lower() for m in _WORD_RE.finditer(text or "")]


def _lemma(word: str) -> str:
    w = (word or "").strip().lower()
    if w.endswith("'s"):
        w = w[:-2]
    if len(w) > 4 and w.endswith("ies"):
        return w[:-3] + "y"
    # boxes / watches / dishes — not apples (that must become apple).
    if len(w) > 4 and (
        w.endswith("xes")
        or w.endswith("zes")
        or w.endswith("ches")
        or w.endswith("shes")
    ):
        return w[:-2]
    if len(w) > 3 and w.endswith("s") and not w.endswith("ss"):
        return w[:-1]
    if len(w) > 5 and w.endswith("ing"):
        stem = w[:-3]
        return stem if len(stem) >= 3 else w
    if len(w) > 4 and w.endswith("ed"):
        return w[:-2]
    return w


def _ensure_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS clip_index (
          doc_id TEXT PRIMARY KEY,
          video_id TEXT NOT NULL,
          video_title TEXT NOT NULL,
          video_url TEXT NOT NULL DEFAULT '',
          sentence_text TEXT NOT NULL,
          prev_text TEXT NOT NULL DEFAULT '',
          next_text TEXT NOT NULL DEFAULT '',
          word_tokens TEXT NOT NULL,
          start_ts REAL NOT NULL,
          end_ts REAL NOT NULL,
          level TEXT NOT NULL,
          cefr TEXT NOT NULL,
          license_status TEXT NOT NULL,
          source_type TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS clip_view (
          user_id INTEGER NOT NULL,
          word TEXT NOT NULL,
          video_id TEXT NOT NULL,
          clip_start REAL NOT NULL,
          clip_end REAL NOT NULL,
          is_complete INTEGER NOT NULL DEFAULT 0,
          view_count INTEGER NOT NULL DEFAULT 0,
          fsrs_written INTEGER NOT NULL DEFAULT 0,
          updated_at REAL NOT NULL,
          PRIMARY KEY (user_id, word, video_id)
        );
        CREATE INDEX IF NOT EXISTS idx_clip_level ON clip_index(level, license_status);
        """
    )


def _seed_row_values(item: dict[str, Any], doc_id: str) -> tuple[Any, ...]:
    tokens = _tokens(str(item.get("sentence_text") or ""))
    return (
        doc_id,
        str(item.get("video_id") or "").strip() or "unknown",
        str(item.get("video_title") or item.get("video_id") or "clip").strip(),
        str(item.get("video_url") or ""),
        str(item.get("sentence_text") or "").strip(),
        str(item.get("prev_text") or ""),
        str(item.get("next_text") or ""),
        json.dumps(tokens, ensure_ascii=False),
        float(item.get("start_ts") or 0),
        float(item.get("end_ts") or 0),
        str(item.get("level") or "初中"),
        str(item.get("cefr") or "A2"),
        str(item.get("license_status") or "cleared"),
        str(item.get("source_type") or "teaching_clip"),
    )


def _upsert_seed_items(
    conn: sqlite3.Connection,
    items: list[dict[str, Any]],
    *,
    doc_prefix: str = "",
) -> int:
    """Insert/refresh clip rows. Returns number of rows written."""
    written = 0
    for i, item in enumerate(items):
        if not str(item.get("sentence_text") or "").strip():
            continue
        if not str(item.get("video_id") or "").strip():
            continue
        explicit = str(item.get("doc_id") or "").strip()
        doc_id = explicit or f"{doc_prefix}{item['video_id']}:{i}"
        conn.execute(
            """
            INSERT OR REPLACE INTO clip_index(
              doc_id, video_id, video_title, video_url, sentence_text, prev_text,
              next_text, word_tokens, start_ts, end_ts, level, cefr,
              license_status, source_type
            ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """,
            _seed_row_values(item, doc_id),
        )
        written += 1
    return written


def _extra_seed_paths() -> list[Path]:
    """Built-in + env-configured JSONL corpora (audiobook / OSS sample indexes)."""
    root = Path(getattr(settings, "media_cache_dir", "") or "media")
    paths: list[Path] = [
        root / "word_clips" / "extra_seeds.jsonl",
        root / "word_clips" / "audiobook_seeds.jsonl",
        root / "word_clips" / "oss_sample_seeds.jsonl",
    ]
    raw = (getattr(settings, "word_clip_extra_seeds", None) or "").strip()
    if raw:
        for part in raw.split(","):
            p = Path(part.strip())
            if p.as_posix():
                paths.append(p)
    # De-dupe while preserving order.
    seen: set[str] = set()
    out: list[Path] = []
    for path in paths:
        key = str(path.resolve()) if path.exists() else str(path)
        if key in seen:
            continue
        seen.add(key)
        out.append(path)
    return out


def _load_jsonl_seeds(path: Path) -> list[dict[str, Any]]:
    if not path.is_file():
        return []
    rows: list[dict[str, Any]] = []
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return []
    for line_no, line in enumerate(text.splitlines(), start=1):
        raw = line.strip()
        if not raw or raw.startswith("#"):
            continue
        try:
            obj = json.loads(raw)
        except json.JSONDecodeError:
            continue
        if isinstance(obj, dict):
            if "doc_id" not in obj:
                vid = str(obj.get("video_id") or "row")
                obj = {**obj, "doc_id": f"ext:{path.stem}:{vid}:{line_no}"}
            rows.append(obj)
    return rows


def _upsert_seeds(conn: sqlite3.Connection) -> None:
    """Insert/refresh MVP teaching rows + external JSONL corpora."""
    _upsert_seed_items(conn, _SEED, doc_prefix="")
    for path in _extra_seed_paths():
        extra = _load_jsonl_seeds(path)
        if extra:
            _upsert_seed_items(conn, extra, doc_prefix=f"ext:{path.stem}:")
    conn.commit()


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(str(_db_path()), check_same_thread=False)
    conn.row_factory = sqlite3.Row
    _ensure_schema(conn)
    _upsert_seeds(conn)
    return conn


def _clamp_clip(start: float, end: float) -> tuple[float, float, float]:
    start = max(0.0, float(start))
    end = max(start + 0.5, float(end))
    duration = end - start
    if duration < 5.0:
        end = start + 5.0
        duration = 5.0
    if duration > 10.0:
        end = start + 10.0
        duration = 10.0
    return round(start, 1), round(end, 1), round(duration, 1)


def _level_ok(row_level: str, want: str) -> bool:
    want_n = (want or "").strip()
    row_n = (row_level or "").strip()
    if not want_n or want_n in {"全部", "all", "ALL"}:
        return True
    if row_n == want_n:
        return True
    # Soft groups for MVP seed coverage.
    groups = {
        "小学": {"小学", "初中"},
        "初中": {"小学", "初中", "高中"},
        "高中": {"初中", "高中", "PET", "KET"},
        "KET": {"初中", "KET", "PET"},
        "PET": {"高中", "PET", "KET"},
        "雅思": {"高中", "雅思", "托福", "PET"},
        "托福": {"高中", "雅思", "托福"},
    }
    return row_n in groups.get(want_n, {want_n})


def search_clip(
    *,
    word: str,
    level: str,
    user_id: int | None = None,
) -> dict[str, Any]:
    lemma = _lemma(word)
    if not lemma:
        return {"hit": False, "reason_code": "NO_MATCH", "clip": None}

    with _LOCK:
        conn = _connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM clip_index
                WHERE license_status = 'cleared'
                """
            ).fetchall()
            candidates: list[sqlite3.Row] = []
            level_hits = 0
            for row in rows:
                tokens = json.loads(row["word_tokens"] or "[]")
                if not isinstance(tokens, list):
                    tokens = []
                # Match query lemma against surface forms and lemmatized tokens
                # (e.g. movies → movie, weekends → weekend).
                surface = {str(t).lower() for t in tokens} | set(
                    _tokens(row["sentence_text"])
                )
                lemmas = {_lemma(t) for t in surface}
                if lemma not in surface and lemma not in lemmas:
                    continue
                level_hits += 1
                if _level_ok(row["level"], level):
                    candidates.append(row)

            if not candidates:
                if level_hits > 0:
                    return {
                        "hit": False,
                        "reason_code": "LEVEL_MISMATCH",
                        "clip": None,
                    }
                # Check if any blocked-only match exists
                blocked = conn.execute(
                    """
                    SELECT 1 FROM clip_index
                    WHERE license_status != 'cleared' AND word_tokens LIKE ?
                    LIMIT 1
                    """,
                    (f'%"{lemma}"%',),
                ).fetchone()
                if blocked:
                    return {
                        "hit": False,
                        "reason_code": "COPYRIGHT_BLOCKED",
                        "clip": None,
                    }
                return {"hit": False, "reason_code": "NO_MATCH", "clip": None}

            # Prefer unseen clips for this user.
            seen: set[str] = set()
            if user_id is not None:
                for r in conn.execute(
                    "SELECT video_id FROM clip_view WHERE user_id=? AND word=?",
                    (int(user_id), lemma),
                ):
                    seen.add(str(r["video_id"]))
            candidates.sort(
                key=lambda r: (
                    1 if str(r["video_id"]) in seen else 0,
                    abs(float(r["end_ts"]) - float(r["start_ts"]) - 7.0),
                )
            )
            best = candidates[0]
            start, end, duration = _clamp_clip(best["start_ts"], best["end_ts"])
            sentence = str(best["sentence_text"])
            # Prefer full surface token (weekends) over bare lemma substring (weekend).
            lower = sentence.lower()
            idx = -1
            surface = lemma
            for tok in _tokens(sentence):
                if tok == lemma or _lemma(tok) == lemma:
                    pos = lower.find(tok)
                    if pos >= 0:
                        idx = pos
                        surface = tok
                        break
            if idx < 0:
                idx = lower.find(lemma)
                surface = lemma if idx >= 0 else lemma
            target = sentence[idx : idx + len(surface)] if idx >= 0 else surface
            before_part = sentence[:idx] if idx >= 0 else ""
            after_part = sentence[idx + len(target) :] if idx >= 0 else sentence
            return {
                "hit": True,
                "reason_code": None,
                "clip": {
                    "video_id": best["video_id"],
                    "video_title": best["video_title"],
                    "video_url": _resolve_video_url(best["video_url"] or ""),
                    "clip_start": start,
                    "clip_end": end,
                    "clip_duration": duration,
                    "subtitle_context": {
                        "before": best["prev_text"] or "",
                        "target_sentence": sentence,
                        "target_word": target,
                        "target_prefix": before_part,
                        "target_suffix": after_part,
                        "after": best["next_text"] or "",
                    },
                    "cefr": best["cefr"],
                    "source_type": best["source_type"],
                    "level": best["level"],
                },
            }
        finally:
            conn.close()


def record_view(
    *,
    user_id: int,
    word: str,
    video_id: str,
    clip_start: float,
    clip_end: float,
    is_complete: bool,
) -> dict[str, Any]:
    lemma = _lemma(word)
    video_id = (video_id or "").strip()
    now = time.time()
    with _LOCK:
        conn = _connect()
        try:
            row = conn.execute(
                """
                SELECT * FROM clip_view
                WHERE user_id=? AND word=? AND video_id=?
                """,
                (int(user_id), lemma, video_id),
            ).fetchone()
            first_fsrs = False
            if row is None:
                fsrs_written = 1 if is_complete else 0
                first_fsrs = bool(is_complete)
                conn.execute(
                    """
                    INSERT INTO clip_view(
                      user_id, word, video_id, clip_start, clip_end,
                      is_complete, view_count, fsrs_written, updated_at
                    ) VALUES (?,?,?,?,?,?,?,?,?)
                    """,
                    (
                        int(user_id),
                        lemma,
                        video_id,
                        float(clip_start),
                        float(clip_end),
                        1 if is_complete else 0,
                        1,
                        fsrs_written,
                        now,
                    ),
                )
                view_count = 1
            else:
                view_count = int(row["view_count"]) + 1
                fsrs_written = int(row["fsrs_written"] or 0)
                if is_complete and fsrs_written == 0:
                    first_fsrs = True
                    fsrs_written = 1
                conn.execute(
                    """
                    UPDATE clip_view SET
                      clip_start=?, clip_end=?,
                      is_complete=MAX(is_complete, ?),
                      view_count=?,
                      fsrs_written=?,
                      updated_at=?
                    WHERE user_id=? AND word=? AND video_id=?
                    """,
                    (
                        float(clip_start),
                        float(clip_end),
                        1 if is_complete else 0,
                        view_count,
                        fsrs_written,
                        now,
                        int(user_id),
                        lemma,
                        video_id,
                    ),
                )
            conn.commit()
            return {
                "ok": True,
                "word": lemma,
                "video_id": video_id,
                "view_count": view_count,
                "is_first_fsrs": first_fsrs,
                "trigger_type": "video_context_study" if first_fsrs else None,
            }
        finally:
            conn.close()
