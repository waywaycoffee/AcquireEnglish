"""Load authorized New Concept English curriculum lesson packs from API data."""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

_NCE_ROOT = Path(__file__).resolve().parents[2] / "data" / "curriculum" / "nce"
_DOC_ID_RES = (
    re.compile(r"^nce-b(?P<book>[1-4])-l(?P<lesson>\d{1,3})$", re.I),
    re.compile(r"^nce-book(?P<book>[1-4])-l(?:esson)?-?(?P<lesson>\d{1,3})$", re.I),
    re.compile(r"^nce:?(?P<book>[1-4]):(?:lesson)?(?P<lesson>\d{1,3})$", re.I),
)


def nce_root() -> Path:
    return _NCE_ROOT


def parse_nce_doc_id(doc_id: str) -> tuple[int, int] | None:
    """Parse ``nce-b1-l3`` / ``nce-book1-l003`` / ``nce:1:lesson3`` style ids."""
    raw = (doc_id or "").strip()
    if not raw:
        return None
    compact = raw.lower().replace("/", "-").replace("_", "-")
    for pattern in _DOC_ID_RES:
        m = pattern.match(compact)
        if m:
            return int(m.group("book")), int(m.group("lesson"))
    return None


def make_nce_doc_id(book: int, lesson: int) -> str:
    return f"nce-b{book}-l{lesson}"


def book_dir(book: int) -> Path:
    return _NCE_ROOT / f"book{int(book)}"


def load_book_index(book: int) -> dict[str, Any] | None:
    path = book_dir(book) / "book.json"
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def load_lesson_pack(book: int, lesson: int) -> dict[str, Any] | None:
    path = book_dir(book) / "lessons" / f"{int(lesson):03d}.json"
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def clear_caches() -> None:
    ingest_stats.cache_clear()


@lru_cache(maxsize=1)
def ingest_stats() -> dict[str, Any]:
    books: list[dict[str, Any]] = []
    total_text = 0
    for book in (1, 2, 3, 4):
        index = load_book_index(book) or {}
        with_text = int(index.get("lesson_count_with_text") or 0)
        expected = int(index.get("lesson_count_expected") or 0)
        total_text += with_text
        books.append(
            {
                "book_number": book,
                "book_id": f"nce-book{book}",
                "lesson_count_expected": expected,
                "lesson_count_with_text": with_text,
                "has_text": with_text > 0,
                "has_media": bool(index.get("has_media")),
            }
        )
    return {
        "books": books,
        "lesson_count_with_text": total_text,
        "books_with_text": sum(1 for b in books if b["has_text"]),
    }


def lesson_to_player_manifest(pack: dict[str, Any]) -> dict[str, Any]:
    book = int(pack.get("book") or 0)
    lesson = int(pack.get("lesson") or 0)
    sentences_in = pack.get("sentences") if isinstance(pack.get("sentences"), list) else []
    sentences: list[dict[str, Any]] = []
    for i, row in enumerate(sentences_in):
        if not isinstance(row, dict):
            continue
        en = str(row.get("en") or "").strip()
        if not en:
            continue
        audio = str(row.get("audioUrl") or row.get("audio_url") or "").strip()
        audio_rel = str(row.get("audioRel") or "").strip()
        sentences.append(
            {
                "id": str(row.get("id") if row.get("id") is not None else i),
                "en": en,
                "cn": str(row.get("cn") or ""),
                "start": float(row.get("start") or 0),
                "end": float(row.get("end") or 0),
                "audioUrl": audio,
                "audioRel": audio_rel,
                "ready": bool(audio),
            }
        )
    title = str(pack.get("title") or f"Lesson {lesson}").strip()
    title_zh = str(pack.get("titleZh") or pack.get("title_zh") or "").strip()
    display = f"{title}" if not title_zh else f"{title} · {title_zh}"
    return {
        "schemaVersion": 1,
        "lessonId": make_nce_doc_id(book, lesson),
        "docId": make_nce_doc_id(book, lesson),
        "book": book,
        "lesson": lesson,
        "title": display,
        "subtitle": f"新概念英语 第{book}册 · Lesson {lesson}",
        "mode": str(pack.get("mode") or "segments"),
        "langMode": str(pack.get("langMode") or "bi"),
        "audioUrl": str(pack.get("audioUrl") or ""),
        "sentences": sentences,
        "source": "nce_curriculum",
        "audioReadyCount": sum(1 for s in sentences if s.get("ready")),
        "audioTotal": len(sentences),
        "hasMedia": False,
    }


def enrich_catalog(catalog: dict[str, Any]) -> dict[str, Any]:
    """Merge on-disk ingest stats into catalog.json payload."""
    stats = ingest_stats()
    by_book = {int(b["book_number"]): b for b in stats["books"]}
    out = dict(catalog)
    books_out: list[dict[str, Any]] = []
    for raw in catalog.get("books") or []:
        if not isinstance(raw, dict):
            continue
        row = dict(raw)
        try:
            num = int(row.get("book_number") or 0)
        except (TypeError, ValueError):
            num = 0
        st = by_book.get(num) or {}
        row["lesson_count_with_text"] = st.get("lesson_count_with_text", 0)
        row["has_text"] = bool(st.get("has_text"))
        row["has_media"] = bool(st.get("has_media") or row.get("has_media"))
        books_out.append(row)
    out["books"] = books_out
    out["ingest"] = stats
    out["content_source"] = (
        "authorized_local_drop"
        if stats["lesson_count_with_text"]
        else catalog.get("content_source")
    )
    return out
