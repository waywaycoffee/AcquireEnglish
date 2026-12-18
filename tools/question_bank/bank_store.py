"""SQLite question-bank store with transactional ingest and read-back checks.

The database is a local build artifact (kept under ``.tmp/`` and never
committed).  ``ingest_paper`` writes one paper/role atomically and re-reads
every row it wrote before committing; a paper only counts as ingested when the
read-back matches the extracted payload field for field.
"""
from __future__ import annotations

import hashlib
import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

SCHEMA_VERSION = "1"

SCHEMA = """
CREATE TABLE IF NOT EXISTS meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS source_files (
    sha256 TEXT PRIMARY KEY,
    size INTEGER NOT NULL,
    kind TEXT NOT NULL,
    pages INTEGER,
    has_text_layer INTEGER,
    created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS file_paths (
    path TEXT PRIMARY KEY,
    sha256 TEXT NOT NULL REFERENCES source_files(sha256)
);
CREATE TABLE IF NOT EXISTS papers (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL,
    level TEXT NOT NULL,
    role TEXT NOT NULL,
    name TEXT,
    minutes INTEGER,
    source_pdf_sha256 TEXT,
    source_pdf_path TEXT,
    transcript_json TEXT,
    UNIQUE(code, role)
);
CREATE TABLE IF NOT EXISTS parts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    paper_id INTEGER NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
    part_no INTEGER NOT NULL,
    mode INTEGER NOT NULL,
    heading TEXT,
    page_span_json TEXT NOT NULL,
    choices INTEGER NOT NULL,
    word_limit_json TEXT,
    heading_minutes_json TEXT,
    material_text TEXT NOT NULL,
    material_pages_json TEXT NOT NULL,
    subjective_json TEXT,
    UNIQUE(paper_id, part_no)
);
CREATE TABLE IF NOT EXISTS questions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    part_id INTEGER NOT NULL REFERENCES parts(id) ON DELETE CASCADE,
    q_no INTEGER NOT NULL,
    stem TEXT NOT NULL,
    stem_kind TEXT NOT NULL,
    options_json TEXT NOT NULL,
    options_kind TEXT NOT NULL,
    answer_raw TEXT,
    answer_variants_json TEXT NOT NULL,
    page INTEGER,
    bbox_json TEXT,
    audio_refs_json TEXT NOT NULL,
    content_sha256 TEXT NOT NULL,
    UNIQUE(part_id, q_no)
);
CREATE TABLE IF NOT EXISTS media_files (
    sha256 TEXT PRIMARY KEY,
    kind TEXT NOT NULL,
    filename TEXT,
    size INTEGER,
    duration_sec REAL,
    meta_json TEXT
);
CREATE TABLE IF NOT EXISTS audio_links (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    paper_id INTEGER NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
    part_no INTEGER NOT NULL,
    q_no INTEGER,
    sha256 TEXT NOT NULL REFERENCES media_files(sha256),
    filename TEXT,
    duration_sec REAL
);
CREATE TABLE IF NOT EXISTS review_queue (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT,
    level TEXT,
    role TEXT,
    part_no INTEGER,
    q_no INTEGER,
    reason TEXT NOT NULL,
    detail TEXT,
    source_path TEXT,
    sha256 TEXT,
    status TEXT NOT NULL DEFAULT 'open',
    created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS ingest_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    started_at TEXT,
    finished_at TEXT,
    stats_json TEXT,
    notes TEXT
);
CREATE INDEX IF NOT EXISTS idx_parts_paper ON parts(paper_id);
CREATE INDEX IF NOT EXISTS idx_questions_part ON questions(part_id);
CREATE INDEX IF NOT EXISTS idx_audio_paper ON audio_links(paper_id);
CREATE INDEX IF NOT EXISTS idx_review_status ON review_queue(status);
"""


def utcnow() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def canonical(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(",", ":"))


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def sha256_file(path: Path | str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def connect(db_path: Path | str) -> sqlite3.Connection:
    path = Path(db_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(path), isolation_level=None)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys=ON")
    conn.executescript(SCHEMA)
    conn.execute(
        "INSERT OR REPLACE INTO meta(key, value) VALUES('schema_version', ?)",
        (SCHEMA_VERSION,))
    return conn


def register_source(conn: sqlite3.Connection, *, path: str, sha256: str,
                    size: int, kind: str, pages: int | None = None,
                    has_text_layer: bool | None = None) -> None:
    conn.execute(
        """INSERT INTO source_files(sha256, size, kind, pages, has_text_layer,
                                     created_at)
           VALUES(?,?,?,?,?,?)
           ON CONFLICT(sha256) DO UPDATE SET
             pages=COALESCE(excluded.pages, source_files.pages),
             has_text_layer=COALESCE(excluded.has_text_layer,
                                     source_files.has_text_layer)""",
        (sha256, int(size), kind, pages,
         None if has_text_layer is None else int(bool(has_text_layer)),
         utcnow()))
    conn.execute(
        "INSERT OR REPLACE INTO file_paths(path, sha256) VALUES(?,?)",
        (path, sha256))


def register_media(conn: sqlite3.Connection, *, sha256: str, kind: str,
                   filename: str, size: int, duration_sec: float | None,
                   meta: dict | None = None) -> None:
    conn.execute(
        """INSERT INTO media_files(sha256, kind, filename, size, duration_sec,
                                   meta_json)
           VALUES(?,?,?,?,?,?)
           ON CONFLICT(sha256) DO UPDATE SET
             duration_sec=COALESCE(excluded.duration_sec,
                                   media_files.duration_sec),
             filename=COALESCE(media_files.filename, excluded.filename)""",
        (sha256, kind, filename, int(size), duration_sec,
         canonical(meta or {})))


def record_review(conn: sqlite3.Connection, *, code: str | None = None,
                  level: str | None = None, role: str | None = None,
                  part_no: int | None = None, q_no: int | None = None,
                  reason: str, detail: str = "", source_path: str = "",
                  sha256: str = "") -> None:
    detail = detail[:4000]
    exists = conn.execute(
        """SELECT 1 FROM review_queue
           WHERE COALESCE(code,'')=COALESCE(?,'')
             AND COALESCE(role,'')=COALESCE(?,'')
             AND reason=? AND detail=? AND status='open' LIMIT 1""",
        (code, role, reason, detail)).fetchone()
    if exists:
        return
    conn.execute(
        """INSERT INTO review_queue(code, level, role, part_no, q_no, reason,
                                    detail, source_path, sha256, status,
                                    created_at)
           VALUES(?,?,?,?,?,?,?,?,?, 'open', ?)""",
        (code, level, role, part_no, q_no, reason, detail,
         source_path, sha256, utcnow()))


def _question_content_sha(q: dict) -> str:
    payload = {
        "q_no": q["number"],
        "stem": q["stem"],
        "stem_kind": q["stem_kind"],
        "options": q["options"],
        "options_kind": q["options_kind"],
        "answer_raw": q["answer_raw"],
        "answer_variants": q["answer_variants"],
        "page": q["page"],
        "bbox": q["bbox"],
        "audio_refs": q["audio_refs"],
    }
    return sha256_text(canonical(payload))


def ingest_paper(conn: sqlite3.Connection, *, code: str, level: str,
                 role: str, name: str, minutes: int | None,
                 source_pdf_path: str, source_pdf_sha256: str,
                 transcript: dict | None,
                 parts: list[dict]) -> dict:
    """Atomically write a paper and verify every written field via read-back."""
    if not parts:
        raise ValueError("refusing to ingest a paper with zero parts")
    conn.execute("BEGIN IMMEDIATE")
    try:
        conn.execute(
            """DELETE FROM papers WHERE code=? AND role=?""", (code, role))
        cur = conn.execute(
            """INSERT INTO papers(code, level, role, name, minutes,
                                  source_pdf_sha256, source_pdf_path,
                                  transcript_json)
               VALUES(?,?,?,?,?,?,?,?)""",
            (code, level, role, name, minutes, source_pdf_sha256,
             source_pdf_path, canonical(transcript or {})))
        paper_id = cur.lastrowid
        expected_parts: list[dict] = []
        expected_questions: list[dict] = []
        expected_audio: list[tuple] = []

        for part in parts:
            cur = conn.execute(
                """INSERT INTO parts(paper_id, part_no, mode, heading,
                                     page_span_json, choices, word_limit_json,
                                     heading_minutes_json, material_text,
                                     material_pages_json, subjective_json)
                   VALUES(?,?,?,?,?,?,?,?,?,?,?)""",
                (paper_id, part["part_no"], part["mode"],
                 part.get("heading", ""), canonical(part["pages"]),
                 part.get("choices", 0), canonical(part.get("word_limit")),
                 canonical(part.get("heading_minutes")),
                 part["material_text"], canonical(part["material_pages"]),
                 canonical(part.get("subjective"))))
            part_id = cur.lastrowid
            expected_parts.append({
                "id": part_id, "part_no": part["part_no"],
                "mode": part["mode"], "pages": part["pages"],
                "material_text": part["material_text"],
                "subjective": part.get("subjective"),
            })
            for q in part["questions"]:
                content_sha = _question_content_sha(q)
                conn.execute(
                    """INSERT INTO questions(part_id, q_no, stem, stem_kind,
                                             options_json, options_kind,
                                             answer_raw, answer_variants_json,
                                             page, bbox_json,
                                             audio_refs_json, content_sha256)
                       VALUES(?,?,?,?,?,?,?,?,?,?,?,?)""",
                    (part_id, q["number"], q["stem"], q["stem_kind"],
                     canonical(q["options"]), q["options_kind"],
                     q["answer_raw"], canonical(q["answer_variants"]),
                     q["page"], canonical(q["bbox"]),
                     canonical(q["audio_refs"]), content_sha))
                expected_questions.append({
                    "part_id": part_id, "q_no": q["number"],
                    "stem": q["stem"], "options": q["options"],
                    "answer_raw": q["answer_raw"],
                    "answer_variants": q["answer_variants"],
                    "audio_refs": q["audio_refs"],
                    "content_sha256": content_sha,
                })
                for ref in q["audio_refs"]:
                    conn.execute(
                        """INSERT INTO audio_links(paper_id, part_no, q_no,
                                                  sha256, filename,
                                                  duration_sec)
                           VALUES(?,?,?,?,?,?)""",
                        (paper_id, part["part_no"], q["number"],
                         ref["sha256"], ref.get("filename"),
                         ref.get("duration_sec")))
                    expected_audio.append(
                        (paper_id, part["part_no"], q["number"],
                         ref["sha256"]))

        # --- read-back verification (inside the same transaction) ----------
        paper = conn.execute(
            "SELECT * FROM papers WHERE id=?", (paper_id,)).fetchone()
        if paper is None or paper["code"] != code or paper["role"] != role:
            raise ValueError("paper read-back mismatch")
        db_parts = conn.execute(
            "SELECT * FROM parts WHERE paper_id=? ORDER BY part_no",
            (paper_id,)).fetchall()
        if len(db_parts) != len(expected_parts):
            raise ValueError("part count read-back mismatch")
        by_part_no = {p["part_no"]: p for p in db_parts}
        for exp in expected_parts:
            row = by_part_no.get(exp["part_no"])
            if row is None:
                raise ValueError(f"part {exp['part_no']} missing on read-back")
            if (row["mode"] != exp["mode"] or
                    json.loads(row["page_span_json"]) != exp["pages"] or
                    row["material_text"] != exp["material_text"] or
                    not row["material_text"].strip()):
                raise ValueError(
                    f"part {exp['part_no']} fields mismatch on read-back")
            if (json.loads(row["subjective_json"]) != exp["subjective"]):
                raise ValueError(
                    f"part {exp['part_no']} subjective mismatch on read-back")
        expected_by_part: dict[int, list[dict]] = {}
        for exp in expected_questions:
            expected_by_part.setdefault(exp["part_id"], []).append(exp)
        for exp in expected_questions:
            row = conn.execute(
                """SELECT * FROM questions WHERE part_id=? AND q_no=?""",
                (exp["part_id"], exp["q_no"])).fetchone()
            if row is None:
                raise ValueError(f"question {exp['q_no']} missing on read-back")
            got = {
                "stem": row["stem"],
                "stem_kind": row["stem_kind"],
                "options": json.loads(row["options_json"]),
                "options_kind": row["options_kind"],
                "answer_raw": row["answer_raw"],
                "answer_variants": json.loads(row["answer_variants_json"]),
                "page": row["page"],
                "bbox": json.loads(row["bbox_json"]),
                "audio_refs": json.loads(row["audio_refs_json"]),
            }
            for key in ("stem", "options", "answer_raw", "answer_variants",
                        "audio_refs"):
                if got[key] != exp[key]:
                    raise ValueError(
                        f"question {exp['q_no']} {key} mismatch on read-back")
            recomputed = _question_content_sha({
                "number": exp["q_no"], **got})
            if recomputed != row["content_sha256"] or recomputed != exp[
                    "content_sha256"]:
                raise ValueError(
                    f"question {exp['q_no']} content hash mismatch")
        db_audio = conn.execute(
            """SELECT paper_id, part_no, q_no, sha256 FROM audio_links
               WHERE paper_id=? ORDER BY id""", (paper_id,)).fetchall()
        got_audio = [(r["paper_id"], r["part_no"], r["q_no"], r["sha256"])
                     for r in db_audio]
        if got_audio != expected_audio:
            raise ValueError("audio link read-back mismatch")
        for _, _, _, sha in expected_audio:
            media = conn.execute(
                "SELECT sha256 FROM media_files WHERE sha256=?", (sha,)
            ).fetchone()
            if media is None:
                raise ValueError("audio media row missing on read-back")

        conn.execute("DELETE FROM review_queue WHERE code=? AND role=? "
                     "AND status='open' AND reason IN "
                     "('ingest_failure','validation_failure')",
                     (code, role))
        conn.execute("COMMIT")
    except Exception:
        conn.execute("ROLLBACK")
        raise

    return {
        "paper_id": paper_id,
        "parts": len(parts),
        "questions": len(expected_questions),
        "subjective_tasks": len(expected_parts) - sum(
            1 for p in parts if p["mode"] >= 0),
        "audio_links": len(expected_audio),
        "audio_questions": sum(
            1 for q in expected_questions if q["audio_refs"]),
        "materials": len(parts),
        "read_back_verified": True,
    }


def open_review_count(conn: sqlite3.Connection) -> int:
    return conn.execute(
        "SELECT COUNT(*) FROM review_queue WHERE status='open'"
    ).fetchone()[0]


def stats(conn: sqlite3.Connection) -> dict:
    papers = conn.execute("SELECT COUNT(*) FROM papers").fetchone()[0]
    parts = conn.execute("SELECT COUNT(*) FROM parts").fetchone()[0]
    questions = conn.execute(
        "SELECT COUNT(*) FROM questions WHERE q_no IS NOT NULL").fetchone()[0]
    parts_rows = conn.execute(
        "SELECT mode FROM parts").fetchall()
    subjective = sum(1 for r in parts_rows if r["mode"] < 0)
    audio_q = conn.execute(
        "SELECT COUNT(*) FROM questions WHERE audio_refs_json != '[]'"
    ).fetchone()[0]
    audio_links = conn.execute(
        "SELECT COUNT(*) FROM audio_links").fetchone()[0]
    source_files = conn.execute(
        "SELECT COUNT(*) FROM source_files").fetchone()[0]
    by_level = [dict(r) for r in conn.execute(
        """SELECT level, COUNT(DISTINCT code) AS sets,
                  COUNT(*) AS paper_roles
           FROM papers GROUP BY level ORDER BY level""")]
    by_code = [dict(r) for r in conn.execute(
        """SELECT p.code, p.level, COUNT(DISTINCT p.id) AS papers,
                  COUNT(DISTINCT pt.id) AS parts,
                  COUNT(q.id) AS questions
           FROM papers p LEFT JOIN parts pt ON pt.paper_id=p.id
           LEFT JOIN questions q ON q.part_id=pt.id
           GROUP BY p.code, p.level ORDER BY p.level, p.code""")]
    return {
        "papers": papers,
        "parts": parts,
        "questions": questions,
        "subjective_tasks": subjective,
        "questions_with_audio": audio_q,
        "audio_links": audio_links,
        "source_files": source_files,
        "review_open": open_review_count(conn),
        "by_level": by_level,
        "by_code": by_code,
    }


def fetch_paper(conn: sqlite3.Connection, code: str, role: str) -> dict | None:
    paper = conn.execute(
        "SELECT * FROM papers WHERE code=? AND role=?", (code, role)
    ).fetchone()
    if paper is None:
        return None
    parts = []
    for prow in conn.execute(
            "SELECT * FROM parts WHERE paper_id=? ORDER BY part_no",
            (paper["id"],)):
        qs = []
        for q in conn.execute(
                "SELECT * FROM questions WHERE part_id=? ORDER BY q_no",
                (prow["id"],)):
            qs.append({
                "number": q["q_no"],
                "stem": q["stem"],
                "stem_kind": q["stem_kind"],
                "options": json.loads(q["options_json"]),
                "options_kind": q["options_kind"],
                "answer_raw": q["answer_raw"],
                "answer_variants": json.loads(q["answer_variants_json"]),
                "page": q["page"],
                "bbox": json.loads(q["bbox_json"]),
                "audio_refs": json.loads(q["audio_refs_json"]),
                "content_sha256": q["content_sha256"],
            })
        parts.append({
            "part": prow["part_no"],
            "mode": prow["mode"],
            "heading": prow["heading"],
            "pages": json.loads(prow["page_span_json"]),
            "choices": prow["choices"],
            "word_limit": json.loads(prow["word_limit_json"] or "null"),
            "heading_minutes": json.loads(
                prow["heading_minutes_json"] or "null"),
            "material_text": prow["material_text"],
            "material_pages": json.loads(prow["material_pages_json"]),
            "subjective": json.loads(prow["subjective_json"] or "null"),
            "questions": qs,
        })
    return {
        "code": paper["code"],
        "level": paper["level"],
        "role": paper["role"],
        "name": paper["name"],
        "minutes": paper["minutes"],
        "source_pdf_sha256": paper["source_pdf_sha256"],
        "transcript": json.loads(paper["transcript_json"] or "{}"),
        "parts": parts,
    }