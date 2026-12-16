"""Whole-book RAZ courses. Only the offline CLI writes or invokes OCR."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import tempfile
from collections import Counter
from pathlib import Path

# Increment when changing the compiler or its text selection rules.
_REVISION = 1
_MAX_BYTES = 128 * 1024
_ID = re.compile(r"raz-[a-zA-Z0-9_-]+")
_META = re.compile(
    r"©|https?://|www\.|\b(?:written by|illustrated by|retold by|photo credits?|"
    r"all rights reserved|reading recovery|fountas|correlation|learning a.z|"
    r"leveled (?:book|reader)|table of contents|glossary|focus question|"
    r"words to know|connections|word count|writing and art|isbn|copyright)\b", re.I
)
_NOISE = re.compile(r"[\x00-\x1f=|_~<>@¢]|(?:\b[A-Z]{2,}\b[ ,.]+){2,}|[a-z][A-Z]{2,}")
_END = re.compile(r"""[.!?]["'’”]?(?=\s|$)""")


def _digest(obj: object) -> str:
    raw = json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(raw.encode()).hexdigest()


def _source(book_id: str, book: dict) -> str:
    pages = [
        (p.get("index"), p.get("image"), p.get("enText"))
        for p in book.get("pages") or [] if isinstance(p, dict)
    ]
    return _digest([_REVISION, book_id, book.get("title"), book.get("level"),
                    book.get("raz_level"), book.get("source_sha256"), pages])


def _root() -> Path:
    from app.config import settings
    return Path(settings.media_cache_dir).expanduser() / ".tapbook-courses"


def _path(root: Path, key: str) -> Path:
    return root / str(_REVISION) / key[:2] / (key + ".json")


def _read(path: Path, book_id: str, key: str, count: int) -> dict | None:
    try:
        if path.is_symlink() or path.stat().st_size > _MAX_BYTES:
            return None
        pack = json.loads(path.read_bytes())
        if not isinstance(pack, dict):
            return None
        fingerprint = pack.pop("fingerprint", None)
        if (pack.get("book_id") != book_id or pack.get("page_count") != count
                or pack.get("version") != 1 or fingerprint != _digest([key, pack])):
            return None
        pack["fingerprint"] = fingerprint
        return pack
    except (OSError, ValueError, RecursionError):
        return None


def published(book_id: str, book: dict, *, root: Path | None = None) -> dict | None:
    """Fast path for book detail. No compilation, vendor calls or image I/O."""
    if not _ID.fullmatch(book_id):
        return None
    key = _source(book_id, book)
    return _read(_path(root or _root(), key), book_id, key, len(book.get("pages") or []))


def _clean(raw: str, title: str) -> str:
    line = " ".join(raw.split())
    if not line or _META.search(line):
        return ""
    # The last full stop separates the story from a merged title/level/folio.
    end = max((m.end() for m in _END.finditer(line)), default=0)
    line = line[:end]
    if not line or len(line) > 3000 or _NOISE.search(line) or re.search(r"\bLevel [A-Z]\b", line):
        return ""
    if line.casefold().strip(".!?") == title.strip().casefold().strip(".!?"):
        return ""
    return line


def _write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        tmp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.replace(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)


def prepare(directory: Path, root: Path, *, ocr: bool = False, force: bool = False,
            publish: bool = False) -> tuple[str, dict | None]:
    from app.services.tapbook_curriculum import compile_lesson

    book_id = directory.name
    if not _ID.fullmatch(book_id) or directory.is_symlink():
        return "unsupported", None
    book = json.loads((directory / "book.json").read_bytes())
    rows = book.get("pages")
    if (book.get("book_id", book_id) != book_id or not isinstance(rows, list)
            or not 2 <= len(rows) <= 128 or not all(isinstance(p, dict) for p in rows)):
        return "unsupported", None
    title = book.get("title") or ""
    key = _source(book_id, book)
    path = _path(root, key)
    existing = _read(path, book_id, key, len(rows))
    if existing and not force:
        return "reused", existing
    # RAZ front matter may contain fluent questions that are not story events.
    pages = [
        "" if (len(rows) >= 7 and i < 2) else _clean(p.get("enText") or "", title)
        for i, p in enumerate(rows)
    ]
    if ocr:
        from app.services.tapbook_course_ocr import supplement
        pages = supplement(directory, book, pages, root / "ocr")
        if len(pages) != len(rows):
            return "misaligned", None
        pages = [_clean(line, title) for line in pages]
    # A few scattered captions or an incomplete scan cannot stand for a book.
    if sum(map(bool, pages)) < max(2, (len(rows) + 2) // 3):
        return "needs_text", None
    lesson = compile_lesson(title, book.get("level") or "A1", pages)
    if not lesson or len({s["page"] for s in lesson["scenes"]}) < 2:
        return "needs_review", None
    for field, line in (("scenes", "sentence"), ("checks", "evidence")):
        for item in lesson[field]:
            page = item["page"]
            if not 0 <= page < len(pages) or not item[line] or item[line] not in pages[page]:
                return "misaligned", None
    pack = {**lesson, "version": 1, "book_id": book_id, "page_count": len(rows),
            "source_pages": pages,
            "page_digest": _digest([[p.get("index"), p.get("image"), p.get("enText")]
                                    for p in rows])}
    pack["fingerprint"] = _digest([key, pack])
    data = json.dumps(pack, ensure_ascii=False, separators=(",", ":")).encode()
    if len(data) > _MAX_BYTES:
        return "too_large", None
    if publish:
        _write(path, data)
    return "published" if publish else "ready", pack


def main() -> int:
    from app.config import settings
    import fcntl

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true", help="Atomically publish accepted plans")
    parser.add_argument("--book", action="append", default=[], help="Exact RAZ id, repeatable")
    parser.add_argument("--ocr", action="store_true", help="Fill missing text from original images")
    parser.add_argument("--force", action="store_true", help="Rebuild accepted plans")
    parser.add_argument("--report", type=Path, help="JSONL with ids, outcomes and coverage only")
    parser.add_argument("--root", type=Path, default=_root(), help="Override course cache for staging")
    args = parser.parse_args()
    source = Path(settings.media_cache_dir).expanduser() / "reading" / "tapbooks"
    if any(not _ID.fullmatch(book) for book in args.book):
        parser.error("expected a RAZ id")
    dirs = ([source / book for book in dict.fromkeys(args.book)] if args.book
            else sorted(p.parent for p in source.glob("raz-*/book.json")))
    if not dirs:
        parser.error("no books found")
    args.root.mkdir(exist_ok=True, parents=True)
    counts = Counter()
    with (args.root / ".writer").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            parser.error("course writer is busy")
        with (args.report or Path(os.devnull)).open("w", encoding="utf-8") as report:
            for directory in dirs:
                try:
                    state, pack = prepare(directory, args.root, ocr=args.ocr,
                                          force=args.force, publish=args.publish)
                    row = {"id": directory.name, "state": state}
                    if pack:
                        row.update(genre=pack["genre"], scenes=len(pack["scenes"]),
                                   checks=len(pack["checks"]), pages=sum(map(bool, pack["source_pages"])))
                except Exception as exc:
                    row = {"id": directory.name, "state": "failed", "error": type(exc).__name__}
                counts[row["state"]] += 1
                print(json.dumps(row), file=report, flush=True)
    print(json.dumps(dict(counts), sort_keys=True))
    return int(bool(counts["failed"]))


if __name__ == "__main__":
    raise SystemExit(main())
