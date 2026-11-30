"""Picture-book karaoke readers (TapBook pipeline output on ECS).

Serves page images + English/Chinese narration URLs + wordTimings for
caption highlight. OCR word boxes remain in book.json for optional hotspot mode.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from fastapi import APIRouter, HTTPException

from app.config import settings
from app.services import content_media as cm

router = APIRouter(prefix="/reading/tapbooks", tags=["reading-tapbooks"])

_ROOT_NAME = "tapbooks"


def _tapbooks_root() -> Path:
    root = Path(settings.media_cache_dir).expanduser() / "reading" / _ROOT_NAME
    root.mkdir(parents=True, exist_ok=True)
    return root


def _catalog_path() -> Path:
    return _tapbooks_root() / "catalog.json"


def _load_catalog() -> dict[str, Any]:
    path = _catalog_path()
    if not path.is_file():
        return {"version": 1, "count": 0, "books": []}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise HTTPException(500, f"点读绘本目录损坏：{exc}") from exc
    if not isinstance(data, dict):
        raise HTTPException(500, "点读绘本目录格式无效")
    books = data.get("books")
    if not isinstance(books, list):
        books = []
    data["books"] = books
    data["count"] = len(books)
    return data


def _book_dir(book_id: str) -> Path:
    candidate = (book_id or "").strip()
    if (
        not candidate
        or "/" in candidate
        or "\\" in candidate
        or any(part in (".", "..") for part in candidate.split("/"))
    ):
        raise HTTPException(400, "book_id 无效")
    root = _tapbooks_root().resolve()
    path = (root / candidate).resolve()
    if root not in path.parents and path != root:
        raise HTTPException(400, "book_id 无效")
    if not path.is_dir():
        raise HTTPException(404, "绘本不存在")
    return path


def _public_book_url(book_id: str, rel: str) -> str:
    return cm.public_url("reading", f"{_ROOT_NAME}/{book_id}/{rel.lstrip('/')}")


def _load_book_json(book_id: str) -> dict[str, Any]:
    book_json = _book_dir(book_id) / "book.json"
    if not book_json.is_file():
        raise HTTPException(404, "绘本数据缺失")
    try:
        detail = json.loads(book_json.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise HTTPException(500, f"绘本数据损坏：{exc}") from exc
    if not isinstance(detail, dict):
        raise HTTPException(500, "绘本数据格式无效")
    return detail


def _rewrite_asset_url(book_id: str, value: Any) -> Any:
    if not isinstance(value, str) or not value.strip():
        return value
    rel = value.strip().lstrip("/")
    if rel.startswith("http://") or rel.startswith("https://"):
        return rel
    return _public_book_url(book_id, rel)


def _enrich_book(raw: dict[str, Any]) -> dict[str, Any]:
    book_id = str(raw.get("book_id") or "").strip()
    if not book_id:
        raise HTTPException(500, "绘本缺少 book_id")
    detail = _load_book_json(book_id)
    book_dir = _book_dir(book_id)

    pages_out: list[dict[str, Any]] = []
    for row in detail.get("pages") or []:
        if not isinstance(row, dict):
            continue
        page = dict(row)
        if page.get("image"):
            page["image_url"] = _rewrite_asset_url(book_id, page["image"])
        if page.get("englishAudio"):
            page["english_audio_url"] = _rewrite_asset_url(
                book_id, page["englishAudio"]
            )
        if page.get("chineseAudio"):
            page["chinese_audio_url"] = _rewrite_asset_url(
                book_id, page["chineseAudio"]
            )
        words_out: list[dict[str, Any]] = []
        for word in page.get("words") or []:
            if not isinstance(word, dict):
                continue
            w = dict(word)
            if w.get("audio"):
                w["audio_url"] = _rewrite_asset_url(book_id, w["audio"])
            words_out.append(w)
        page["words"] = words_out
        pages_out.append(page)

    cover_rel = raw.get("cover_relpath") or "cover.jpg"
    cover_path = book_dir / str(cover_rel)
    if not cover_path.is_file() and pages_out:
        first_image = str((pages_out[0].get("image") or "")).strip()
        if first_image:
            cover_rel = first_image
            cover_path = book_dir / first_image.replace("/", "\\")

    return {
        "book_id": book_id,
        "schema_version": detail.get("schemaVersion") or 1,
        "title": detail.get("title") or raw.get("title"),
        "source_language": detail.get("sourceLanguage") or "en",
        "translation_language": detail.get("translationLanguage") or "zh-CN",
        "level": detail.get("level") or raw.get("level") or "A1",
        "page_count": len(pages_out),
        "presentation": detail.get("presentation") or {},
        "reader_theme": detail.get("readerTheme") or {},
        "voices": detail.get("voices") or {},
        "cover_url": _public_book_url(book_id, cover_rel)
        if cover_path.is_file() or pages_out
        else None,
        "pages": pages_out,
        "built_at": detail.get("built_at") or raw.get("built_at"),
        "license_note": detail.get("license_note")
        or raw.get("license_note")
        or "TapBook pipeline (PolyForm Noncommercial). Book content rights remain with original publishers.",
        "pipeline": detail.get("pipeline") or raw.get("pipeline") or "tapbook",
    }


def _scan_packaged_books() -> list[dict[str, Any]]:
    """Discover `tapbooks/*/book.json` even when catalog.json lags behind uploads."""
    root = _tapbooks_root()
    found: list[dict[str, Any]] = []
    try:
        children = sorted(root.iterdir(), key=lambda p: p.name.lower())
    except OSError:
        return found
    for child in children:
        if not child.is_dir():
            continue
        book_json = child / "book.json"
        if not book_json.is_file():
            continue
        book_id = child.name
        title = book_id
        level = "A1"
        page_count = 0
        try:
            detail = json.loads(book_json.read_text(encoding="utf-8"))
            if isinstance(detail, dict):
                title = str(detail.get("title") or title).strip() or title
                level = str(detail.get("level") or level).strip() or level
                pages = detail.get("pages")
                if isinstance(pages, list):
                    page_count = len(pages)
                if detail.get("book_id"):
                    book_id = str(detail.get("book_id")).strip() or book_id
        except (OSError, json.JSONDecodeError):
            pass
        cover_rel = "cover.jpg"
        if not (child / cover_rel).is_file():
            # Fall back to first page image if present in book.json later via enrich.
            cover_rel = "cover.jpg"
        found.append(
            {
                "book_id": book_id,
                "title": title,
                "level": level,
                "page_count": page_count,
                "cover_relpath": cover_rel,
                "pipeline": "tapbook",
                "discovered": True,
            }
        )
    return found


@router.get("")
async def list_tapbooks() -> dict[str, Any]:
    catalog = _load_catalog()
    by_id: dict[str, dict[str, Any]] = {}
    for row in catalog.get("books") or []:
        if not isinstance(row, dict):
            continue
        book_id = str(row.get("book_id") or "").strip()
        if not book_id:
            continue
        by_id[book_id] = dict(row)
    for row in _scan_packaged_books():
        book_id = str(row.get("book_id") or "").strip()
        if not book_id:
            continue
        # Catalog wins for metadata; scan fills gaps / new uploads.
        by_id.setdefault(book_id, row)
    books = []
    for book_id in sorted(by_id.keys()):
        item = by_id[book_id]
        item.setdefault("cover_url", _public_book_url(book_id, "cover.jpg"))
        item.setdefault("book_json_url", _public_book_url(book_id, "book.json"))
        books.append(item)
    return {"version": catalog.get("version", 1), "count": len(books), "books": books}


@router.get("/{book_id}")
async def get_tapbook(book_id: str) -> dict[str, Any]:
    catalog = _load_catalog()
    raw = next(
        (
            row
            for row in catalog.get("books") or []
            if isinstance(row, dict) and row.get("book_id") == book_id
        ),
        {"book_id": book_id},
    )
    return _enrich_book(raw)