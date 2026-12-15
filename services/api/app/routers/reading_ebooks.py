"""Shared curated ebooks under media/reading/ebooks/{series}/ (not in the APK).

Harry Potter and similar personal-learning corpora are stored as plain text on
ECS. The App lists series metadata, then downloads one book at a time into the
local reading library.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import JSONResponse

from app.config import settings
from app.deps import get_current_user
from app.models import User

router = APIRouter(prefix="/reading/ebooks", tags=["reading-ebooks"])

_DOC_ID_RE = re.compile(r"^ebook-[a-z0-9-]+-\d{2}$")
# Test ingests (绘本碎片、分级新闻) are not novels. Short Lit2Go pieces too.
_SKIP_SERIES = frozenset({"freekids", "newsinlevels", "onestop"})
_MIN_NOVEL_WORDS = 8000

# Original study jackets on ECS. Not publisher or film artwork.
_HP_COVERS = {
    "ebook-harry-potter-01": "/media/reading/covers/e938f2b58767e37e6428.jpg",
    "ebook-harry-potter-02": "/media/reading/covers/f455d6fe31d752327a40.jpg",
    "ebook-harry-potter-03": "/media/reading/covers/412a0ce3e40562e5f74a.jpg",
    "ebook-harry-potter-04": "/media/reading/covers/cb985030e24ec3e3e4bc.jpg",
    "ebook-harry-potter-05": "/media/reading/covers/82c9dc7abd4a1b90bc09.jpg",
    "ebook-harry-potter-06": "/media/reading/covers/08ba80fdfc9ad1a54dd5.jpg",
    "ebook-harry-potter-07": "/media/reading/covers/3b4bd2a5cd25b07eb6b0.jpg",
}


def include_curated_ebook(series_id: str, word_count: int) -> bool:
    """True when a curated book belongs on the novel shelf."""
    if (series_id or "").strip().lower() in _SKIP_SERIES:
        return False
    try:
        words = int(word_count or 0)
    except (TypeError, ValueError):
        words = 0
    return words >= _MIN_NOVEL_WORDS


def _ebooks_root() -> Path:
    return Path(settings.media_cache_dir) / "reading" / "ebooks"


def _series_dirs() -> list[Path]:
    root = _ebooks_root()
    if not root.is_dir():
        return []
    out: list[Path] = []
    for path in sorted(root.iterdir()):
        if path.is_dir() and (path / "series.json").is_file():
            out.append(path)
    return out


def _load_series(path: Path) -> dict:
    try:
        data = json.loads((path / "series.json").read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(500, f"Invalid series manifest: {path.name}") from exc
    if not isinstance(data, dict):
        raise HTTPException(500, f"Invalid series manifest: {path.name}")
    return data


def _find_book(doc_id: str) -> tuple[dict, Path, dict]:
    if not _DOC_ID_RE.fullmatch(doc_id):
        raise HTTPException(400, "Unsupported ebook id")
    for series_dir in _series_dirs():
        manifest = _load_series(series_dir)
        for book in manifest.get("books") or []:
            if not isinstance(book, dict):
                continue
            if str(book.get("doc_id") or "") != doc_id:
                continue
            rel = str(book.get("rel_text") or "").replace("\\", "/")
            if ".." in rel.split("/"):
                raise HTTPException(400, "Invalid book path")
            text_path = series_dir / rel
            if not text_path.is_file():
                raise HTTPException(404, "Ebook text missing on server")
            return manifest, text_path, book
    raise HTTPException(404, "Ebook not found")


@router.get("/series")
async def list_series(user: User = Depends(get_current_user)):
    """List curated series available for the App reading columns."""
    _ = user
    series = []
    for path in _series_dirs():
        manifest = _load_series(path)
        books = []
        for book in manifest.get("books") or []:
            if not isinstance(book, dict):
                continue
            doc_id = str(book.get("doc_id") or "")
            if not _DOC_ID_RE.fullmatch(doc_id):
                continue
            series_id = str(manifest.get("series_id") or path.name)
            if not include_curated_ebook(series_id, book.get("word_count") or 0):
                continue
            books.append(
                {
                    "doc_id": doc_id,
                    "index": book.get("index"),
                    "title": book.get("title") or "",
                    "title_zh": book.get("title_zh") or "",
                    "display_title": book.get("display_title")
                    or book.get("title")
                    or "",
                    "author": book.get("author") or manifest.get("author") or "",
                    "word_count": book.get("word_count") or 0,
                    "content_hash": book.get("content_hash") or "",
                    "level": book.get("level") or "B2",
                }
            )
        if not books:
            continue
        series.append(
            {
                "series_id": manifest.get("series_id") or path.name,
                "series_title": manifest.get("series_title") or path.name,
                "author": manifest.get("author") or "",
                "count": len(books),
                "books": books,
            }
        )
    return {"count": len(series), "series": series}


@router.get("/books/{doc_id}")
async def get_book(doc_id: str, user: User = Depends(get_current_user)):
    """Return one ebook as a ReadingDoc-compatible payload (plain text included)."""
    _ = user
    manifest, text_path, book = _find_book(doc_id)
    try:
        plain = text_path.read_text(encoding="utf-8")
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(500, "Failed to read ebook text") from exc
    if len(plain.strip()) < 200:
        raise HTTPException(502, "Ebook text is empty")
    series_id = str(manifest.get("series_id") or "")
    series_title = str(manifest.get("series_title") or series_id)
    index = int(book.get("index") or 0)
    title = str(book.get("display_title") or book.get("title") or doc_id)
    title_zh = str(book.get("title_zh") or "")
    author = str(book.get("author") or manifest.get("author") or "")
    payload = {
        "id": doc_id,
        "title": title,
        "titleZh": title_zh,
        "sourceType": "catalog",
        "level": str(book.get("level") or "B2"),
        "plainText": plain,
        "segments": [],
        "courseId": series_id,
        "episodeId": f"{index:02d}" if index else "",
        "courseTitle": series_title,
        "episodeTitle": author,
        "sourceLabel": "云端书库",
        "coverUrl": _HP_COVERS.get(doc_id, ""),
        "createdAt": None,
        "builtin": False,
        "contentHash": str(book.get("content_hash") or ""),
        "netdiskPath": "",
    }
    return JSONResponse(payload)
