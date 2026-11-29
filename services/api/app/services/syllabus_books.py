"""First-party syllabus books hosted on the API (not embedded in the app)."""

from __future__ import annotations

import json
import logging
import os
import re
import threading
from pathlib import Path

from app.config import settings
from app.services.aewb_vocab import marketplace_stub

log = logging.getLogger(__name__)

# Sidecar written beside the JSON books. Dotfile so a crash leftover is easy
# to spot, and list_catalog skips dotfiles so it is never treated as a book.
_INDEX_NAME = ".catalog-index.json"
_INDEX_VERSION = 1
# String-array books and odd headers are small. Large vault files stay on the
# streaming counter so a catalog refresh never materializes `words`.
_SMALL_FALLBACK_BYTES = 256 * 1024
# `word` is the first key of each entry in this corpus. Requiring the brace
# avoids counting a gloss that merely contains the characters `"word":`.
_WORD_FIELD = re.compile(r'\{\s*"word"\s*:\s*"((?:[^"\\]|\\.)*)"')

_lock = threading.Lock()
_catalog_sig: tuple | None = None
_catalog_items: tuple[dict, ...] = ()


def syllabus_data_root() -> Path:
    """Packaged JSON under services/api/data/syllabus, with media fallback."""
    packaged = Path(__file__).resolve().parents[2] / "data" / "syllabus"
    if packaged.is_dir():
        return packaged
    fallback = Path(settings.media_cache_dir).expanduser() / "syllabus"
    fallback.mkdir(parents=True, exist_ok=True)
    return fallback


def _public_base() -> str:
    return settings.media_public_base.rstrip("/")


def _safe_book_id(book_id: str) -> str:
    bid = (book_id or "").strip()
    if not bid or "/" in bid or "\\" in bid or ".." in bid:
        raise ValueError("非法书本 id")
    return bid


def book_path(book_id: str) -> Path:
    return syllabus_data_root() / f"{_safe_book_id(book_id)}.json"


def load_book_json(book_id: str) -> dict:
    path = book_path(book_id)
    if not path.is_file():
        raise FileNotFoundError(book_id)
    raw = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(raw, dict):
        raise ValueError("词书 JSON 格式错误")
    return raw


def _word_count(payload: dict) -> int:
    words = payload.get("words")
    if not isinstance(words, list):
        return 0
    return sum(
        1
        for item in words
        if (isinstance(item, dict) and str(item.get("word") or "").strip())
        or (isinstance(item, str) and item.strip())
    )


def _kind_of(payload: dict) -> str:
    raw = str(payload.get("kind") or "").strip().lower()
    if raw in {"pattern", "sentence"}:
        return "pattern"
    if raw in {"foundation", "phonics", "ipa"}:
        return "foundation"
    return "word"


_cover_mod: object | None = None
_cover_checked = False


def cover_url_for_book(book_id: str) -> str:
    """Jacket URL when the cover registry is installed. Empty if it is not."""
    global _cover_mod, _cover_checked
    if not _cover_checked:
        _cover_checked = True
        try:
            from app.services import wordbook_covers as covers
        except ImportError:
            covers = None
        _cover_mod = covers
    covers = _cover_mod
    if covers is None:
        return ""
    return covers.cover_url_for(book_id)


def catalog_entry(payload: dict, *, path: Path) -> dict:
    book_id = str(payload.get("id") or path.stem).strip()
    entry = {
        "id": book_id,
        "title": str(payload.get("title") or book_id).strip(),
        "kind": _kind_of(payload),
        "examTag": str(payload.get("examTag") or "").strip(),
        "disclaimer": str(payload.get("disclaimer") or "").strip(),
        "wordCount": _word_count(payload),
        "bytes": path.stat().st_size if path.is_file() else 0,
        "url": f"{_public_base()}/api/syllabus/books/{book_id}",
        "coverUrl": cover_url_for_book(book_id),
    }
    market = marketplace_stub(payload)
    if market:
        entry["marketplace"] = market
    return entry


def _json_unescape(raw: str) -> str:
    if "\\" not in raw:
        return raw
    try:
        decoded = json.loads(f'"{raw}"')
    except json.JSONDecodeError:
        return raw
    return decoded if isinstance(decoded, str) else raw


def _header_payload(text: str, words_at: int) -> dict:
    """Parse the object keys that sit before the words array."""
    if words_at < 0:
        return {}
    prefix = text[:words_at].rstrip()
    if prefix.endswith(","):
        prefix = prefix[:-1].rstrip()
    if not prefix.endswith("}"):
        prefix += "}"
    try:
        payload = json.loads(prefix)
    except json.JSONDecodeError:
        return {}
    return payload if isinstance(payload, dict) else {}


def _count_word_fields(text: str, words_at: int) -> int:
    if words_at < 0:
        return 0
    total = 0
    for match in _WORD_FIELD.finditer(text, words_at):
        if _json_unescape(match.group(1)).strip():
            total += 1
    return total


def _scan_book(path: Path, st: os.stat_result) -> dict:
    """Metadata + wordCount. Does not build the words list for vault-sized files."""
    blank = {"mtime_ns": st.st_mtime_ns, "size": st.st_size, "wordCount": 0}
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return blank
    words_at = text.find('"words"')
    meta = _header_payload(text, words_at)
    count = _count_word_fields(text, words_at)
    if (not meta or count <= 0) and st.st_size <= _SMALL_FALLBACK_BYTES:
        try:
            payload = json.loads(text)
        except json.JSONDecodeError:
            payload = None
        if isinstance(payload, dict):
            meta = payload
            count = _word_count(payload)
    if not meta or count <= 0:
        return blank
    book_id = str(meta.get("id") or path.stem).strip()
    if not book_id:
        return blank
    record = {
        "mtime_ns": st.st_mtime_ns,
        "size": st.st_size,
        "id": book_id,
        "title": str(meta.get("title") or book_id).strip(),
        "kind": _kind_of(meta),
        "examTag": str(meta.get("examTag") or "").strip(),
        "disclaimer": str(meta.get("disclaimer") or "").strip(),
        "wordCount": count,
    }
    market = marketplace_stub(meta)
    if market:
        record["marketplace"] = market
    return record


def _book_files(root: Path) -> list[tuple[Path, os.stat_result]]:
    rows: list[tuple[Path, os.stat_result]] = []
    try:
        paths = list(root.glob("*.json"))
    except OSError:
        return rows
    for path in paths:
        if path.name.startswith("."):
            continue
        try:
            rows.append((path, path.stat()))
        except OSError:
            continue
    rows.sort(key=lambda row: row[0].name)
    return rows


def _registry_sig(root: Path) -> tuple[int, int]:
    registry = root / "_covers" / "registry.json"
    try:
        st = registry.stat()
    except OSError:
        return (0, 0)
    return (st.st_mtime_ns, st.st_size)


def _signature(
    rows: list[tuple[Path, os.stat_result]],
    registry: tuple[int, int],
) -> tuple:
    return (
        registry,
        tuple((path.name, st.st_mtime_ns, st.st_size) for path, st in rows),
    )


def _index_path(root: Path) -> Path:
    return root / _INDEX_NAME


def _load_index(path: Path) -> dict:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError, UnicodeError):
        return {"version": _INDEX_VERSION, "files": {}}
    if not isinstance(raw, dict) or raw.get("version") != _INDEX_VERSION:
        return {"version": _INDEX_VERSION, "files": {}}
    files = raw.get("files")
    if not isinstance(files, dict):
        return {"version": _INDEX_VERSION, "files": {}}
    return {"version": _INDEX_VERSION, "files": files}


def _write_index(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    blob = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(blob, encoding="utf-8")
    tmp.replace(path)


def _record_fresh(record: object, st: os.stat_result) -> bool:
    return (
        isinstance(record, dict)
        and record.get("mtime_ns") == st.st_mtime_ns
        and record.get("size") == st.st_size
    )


def _emit(record: dict, size: int) -> dict | None:
    book_id = str(record.get("id") or "").strip()
    if not book_id or int(record.get("wordCount") or 0) <= 0:
        return None
    item = {
        "id": book_id,
        "title": str(record.get("title") or book_id).strip(),
        "kind": str(record.get("kind") or "word"),
        "examTag": str(record.get("examTag") or "").strip(),
        "disclaimer": str(record.get("disclaimer") or "").strip(),
        "wordCount": int(record["wordCount"]),
        "bytes": size,
        "url": f"{_public_base()}/api/syllabus/books/{book_id}",
        "coverUrl": cover_url_for_book(book_id),
    }
    market = record.get("marketplace")
    if isinstance(market, dict):
        item["marketplace"] = market
    return item


def _list_catalog_locked(*, refresh: bool) -> list[dict]:
    global _catalog_sig, _catalog_items
    root = syllabus_data_root()
    rows = _book_files(root)
    registry = _registry_sig(root)
    sig = _signature(rows, registry)
    if not refresh and _catalog_items and sig == _catalog_sig:
        return list(_catalog_items)

    index = _load_index(_index_path(root))
    files: dict = index["files"]
    seen: set[str] = set()
    dirty = False
    rescanned = 0
    items: list[dict] = []
    for path, st in rows:
        seen.add(path.name)
        record = files.get(path.name)
        if not _record_fresh(record, st):
            record = _scan_book(path, st)
            files[path.name] = record
            dirty = True
            rescanned += 1
        emitted = _emit(record, st.st_size)
        if emitted is not None:
            items.append(emitted)
    for name in list(files):
        if name not in seen:
            files.pop(name, None)
            dirty = True
    if dirty:
        try:
            _write_index(_index_path(root), index)
        except OSError:
            log.warning("syllabus catalog index write failed", exc_info=True)
        log.info(
            "syllabus catalog indexed %s books (%s files rescanned)",
            len(items),
            rescanned,
        )
    items.sort(key=lambda item: (str(item.get("title") or ""), str(item.get("id") or "")))
    _catalog_sig = sig
    _catalog_items = tuple(items)
    return list(items)


def list_catalog(*, refresh: bool = False) -> list[dict]:
    with _lock:
        return _list_catalog_locked(refresh=refresh)


def build_catalog(*, kind: str | None = None, refresh: bool = False) -> dict:
    items = list_catalog(refresh=refresh)
    want = (kind or "").strip().lower()
    if want in {"word", "pattern", "foundation"}:
        items = [item for item in items if item.get("kind") == want]
    return {
        "version": 1,
        "count": len(items),
        "base_url": _public_base(),
        "items": items,
    }
