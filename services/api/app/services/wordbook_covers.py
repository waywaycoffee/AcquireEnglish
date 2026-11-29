"""Word-book jacket registry.

Covers are keyed by syllabus book id and never written into the word-list
JSON. Files live at ``misc/wordbook-covers/{id}.jpg`` on OSS (and the ECS
media cache). The App reads ``coverUrl`` from the catalog.

Search + AI generation: ``tools/syllabus/seed_wordbook_covers.py``.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

_SAFE_ID = re.compile(r"[^A-Za-z0-9_-]+")
NAMESPACE = "misc"
COVER_PREFIX = "wordbook-covers"

_mtime: float = -1.0
_items: dict[str, dict[str, Any]] = {}


def registry_path() -> Path:
    """Sidecar next to syllabus JSON. Not a ``*.json`` book (subdirectory)."""
    root = Path(__file__).resolve().parents[2] / "data" / "syllabus" / "_covers"
    return root / "registry.json"


def safe_cover_name(book_id: str) -> str:
    text = _SAFE_ID.sub("_", (book_id or "").strip()).strip("_")
    return (text or "book")[:80]


def relative_for(book_id: str) -> str:
    return f"{COVER_PREFIX}/{safe_cover_name(book_id)}.jpg"


def reset_cover_cache() -> None:
    global _mtime, _items
    _mtime = -1.0
    _items = {}


def load_registry() -> dict[str, dict[str, Any]]:
    global _mtime, _items
    path = registry_path()
    try:
        mtime = path.stat().st_mtime
    except OSError:
        _mtime = -1.0
        _items = {}
        return {}
    if mtime == _mtime:
        return _items
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        _mtime = mtime
        _items = {}
        return {}
    items = raw.get("items") if isinstance(raw, dict) else None
    parsed: dict[str, dict[str, Any]] = {}
    if isinstance(items, dict):
        for key, value in items.items():
            if isinstance(value, dict):
                parsed[str(key)] = value
    _mtime = mtime
    _items = parsed
    return parsed


def cover_url_for(book_id: str) -> str:
    """Public jacket URL, or empty when this book has no cover yet."""
    item = load_registry().get((book_id or "").strip())
    if not isinstance(item, dict):
        return ""
    rel = str(item.get("relative") or "").strip().lstrip("/")
    source = str(item.get("source") or "")
    stored = str(item.get("coverUrl") or item.get("cover_url") or "").strip()
    if source in {"miss", "error"} or not stored:
        if not stored.startswith(("http://", "https://", "/media/")):
            return ""
    if stored.startswith(("http://", "https://", "/media/")):
        return stored
    built = ""
    if rel:
        try:
            from app.services import content_media as cm

            built = cm.public_url(NAMESPACE, rel)
        except Exception:  # noqa: BLE001
            built = ""
    if isinstance(built, str) and built.startswith("http"):
        return built
    if stored.startswith("http") or stored.startswith("/media/"):
        return stored
    return built or stored
