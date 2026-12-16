"""Picture-book karaoke readers (TapBook pipeline output on ECS).

Serves page images + English/Chinese narration URLs + wordTimings for
caption highlight. OCR word boxes remain in book.json for optional hotspot mode.
"""

from __future__ import annotations

import asyncio
import gzip
import hashlib
import json
import time
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import content_media as cm
from app.services import oss_storage
from app.services import tapbook_course, tapbook_prepared, tapbook_vision

router = APIRouter(prefix="/reading/tapbooks", tags=["reading-tapbooks"])

_ROOT_NAME = "tapbooks"
# List used to re-read every book.json on each open; cache + skip known ids.
_LIST_CACHE_TTL_SEC = 30.0
_list_cache_at = 0.0
_list_cache_payload: dict[str, Any] | None = None
# 整包 ~1MB；移动端每次进书架都要它，按 ETag 缓存一份 gzip 结果，避免每请求重压。
_list_gzip_cache: tuple[str, bytes] | None = None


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


# Shelf jackets only. Page images and audio stay at the original object.
# Longest edge matches the on-screen cover (about 420×640).
_SHELF_COVER_PROCESS = "image/resize,m_lfit,w_420,h_640/quality,q_80"
_SHELF_IMAGE_SUFFIXES = (".jpg", ".jpeg", ".png", ".webp")


def _public_book_url(book_id: str, rel: str, *, shelf: bool = False) -> str:
    """OSS object when OSS is configured.

    A copy on the ECS disk is only a migration cache. Clients read
    ``reading/tapbooks/{book}/{file}`` from OSS. Cover URLs ask OSS to
    resize the JPEG in place; page images and narration stay original.
    ``content_media.public_url`` falls back to the ECS ``/media/`` URL
    only when OSS is not configured.
    """
    clean = rel.strip().replace("\\", "/").lstrip("/")
    if not clean or ".." in Path(clean).parts:
        clean = "cover.jpg"
    process = None
    if shelf and clean.lower().endswith(_SHELF_IMAGE_SUFFIXES):
        process = _SHELF_COVER_PROCESS
    return cm.public_url(
        "reading",
        f"{_ROOT_NAME}/{book_id}/{clean}",
        image_process=process,
    )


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

    cover_rel = _cover_relpath_for(book_id, str(raw.get("cover_relpath") or "cover.jpg"))
    cover_path = book_dir / cover_rel
    if not cover_path.is_file() and pages_out:
        first_image = str(pages_out[0].get("image") or "").strip()
        if first_image:
            cover_rel = first_image
            cover_path = book_dir / first_image

    raz_level = str(
        detail.get("raz_level") or raw.get("raz_level") or ""
    ).strip() or _raz_level_from_book_id(book_id)
    payload: dict[str, Any] = {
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
        "cover_url": _public_book_url(book_id, cover_rel, shelf=True)
        if cover_path.is_file() or pages_out
        else None,
        "pages": pages_out,
        "built_at": detail.get("built_at") or raw.get("built_at"),
        "license_note": detail.get("license_note")
        or raw.get("license_note")
        or "TapBook pipeline (PolyForm Noncommercial). Book content rights remain with original publishers.",
        "pipeline": detail.get("pipeline") or raw.get("pipeline") or "tapbook",
    }
    if raz_level:
        payload["raz_level"] = raz_level
    series = str(detail.get("series") or raw.get("series") or "").strip()
    if not series and book_id.lower().startswith("raz-"):
        series = "RAZ"
    if series:
        payload["series"] = series
    course = tapbook_course.published(book_id, detail)
    if course:
        payload["prepared_course"] = course
    return payload


def _raz_level_from_book_id(book_id: str) -> str:
    """Parse AA…Z from ids like raz-aa-pasta / raz-a-smile."""
    name = (book_id or "").strip().lower()
    if not name.startswith("raz-"):
        return ""
    rest = name[4:]
    if rest.startswith("aa"):
        return "AA"
    if rest and rest[0].isalpha() and (len(rest) == 1 or rest[1] in "-_"):
        return rest[0].upper()
    return ""


def _peek_book_meta(book_json: Path, fallback_id: str) -> dict[str, Any]:
    """Read only the small metadata fields from book.json (avoid full OCR parse)."""
    title = fallback_id
    level = "A1"
    raz_level = ""
    page_count = 0
    book_id = fallback_id
    series = ""
    cover_relpath = "cover.jpg"
    try:
        # Most TapBook JSONs put title/level near the top; cap read for open speed.
        raw = book_json.read_text(encoding="utf-8")
        if len(raw) > 256_000:
            # Huge packs: prefer lightweight markers over full json.loads.
            head = raw[:120_000]
            for key in ("title", "level", "raz_level", "book_id", "series", "cover"):
                needle = f'"{key}"'
                idx = head.find(needle)
                if idx < 0:
                    continue
                colon = head.find(":", idx + len(needle))
                if colon < 0:
                    continue
                frag = head[colon + 1 : colon + 200].lstrip()
                if frag.startswith('"'):
                    end = frag.find('"', 1)
                    if end > 1:
                        value = frag[1:end].strip()
                        if key == "title" and value:
                            title = value
                        elif key == "level" and value:
                            level = value
                        elif key == "raz_level" and value:
                            raz_level = value
                        elif key == "book_id" and value:
                            book_id = value
                        elif key == "series" and value:
                            series = value
                        elif key == "cover" and value:
                            cover_relpath = value
            page_count = head.count('"index"')
            if page_count <= 0:
                page_count = raw.count('"index"')
        else:
            detail = json.loads(raw)
            if isinstance(detail, dict):
                title = str(detail.get("title") or title).strip() or title
                level = str(detail.get("level") or level).strip() or level
                raz_level = str(detail.get("raz_level") or "").strip()
                series = str(detail.get("series") or "").strip()
                cover = str(detail.get("cover") or "").strip()
                if cover:
                    cover_relpath = cover
                pages = detail.get("pages")
                if isinstance(pages, list):
                    page_count = len(pages)
                if detail.get("book_id"):
                    book_id = str(detail.get("book_id")).strip() or book_id
    except (OSError, json.JSONDecodeError, ValueError):
        pass
    if not raz_level:
        raz_level = _raz_level_from_book_id(book_id)
    if not series and book_id.lower().startswith("raz-"):
        series = "RAZ"
    out: dict[str, Any] = {
        "book_id": book_id,
        "title": title,
        "level": level,
        "page_count": page_count,
        "cover_relpath": cover_relpath,
        "pipeline": "tapbook",
        "discovered": True,
    }
    if raz_level:
        out["raz_level"] = raz_level
    if series:
        out["series"] = series
    return out


def _scan_packaged_books(*, known_ids: set[str] | None = None) -> list[dict[str, Any]]:
    """Discover dirs with book.json that catalog.json has not listed yet.

    Catalog rows already carry title/cover — re-parsing every OCR-heavy book.json
    on each shelf open was the main ECS stall for 绘本.
    """
    root = _tapbooks_root()
    found: list[dict[str, Any]] = []
    known = known_ids or set()
    try:
        children = sorted(root.iterdir(), key=lambda p: p.name.lower())
    except OSError:
        return found
    for child in children:
        if not child.is_dir():
            continue
        # Directory name is the stable book_id for packaged uploads.
        if child.name in known:
            continue
        book_json = child / "book.json"
        if not book_json.is_file():
            continue
        found.append(_peek_book_meta(book_json, child.name))
    return found


def _cover_relpath_for(book_id: str, preferred: str) -> str:
    """Cheap cover resolution for the shelf cards.

    Magazine packs ship only page assets (no cover.jpg), so the shelf used to
    point at a 404 object and showed an empty card. One stat per book keeps
    the shelf open as cheap as before — do not parse book.json here.
    """
    book_dir = _tapbooks_root() / book_id
    rel = preferred.strip().replace(chr(92), "/").lstrip("/") or "cover.jpg"
    if ".." in Path(rel).parts:
        rel = "cover.jpg"
    # Use a dedicated jacket before a PDF spread, even across pack versions.
    if Path(rel).stem.lower() == "cover" and (book_dir / rel).is_file():
        return rel
    try:
        dirs = [book_dir] + sorted(
            (child for child in book_dir.iterdir() if child.is_dir()), reverse=True
        )
        for directory in dirs:
            for name in ("cover.jpg", "cover.png", "cover.webp", "assets/cover.jpg"):
                hit = directory / name
                if hit.is_file():
                    return hit.relative_to(book_dir).as_posix()
        if (book_dir / rel).is_file():
            return rel
        for directory in dirs:
            for name in ("assets/page-001.jpg", "assets/page-000.jpg", "assets/page-1.jpg", "page-001.jpg"):
                hit = directory / name
                if hit.is_file():
                    return hit.relative_to(book_dir).as_posix()
    except OSError:
        pass
    return rel


def shelf_thumbnail_name(relative: str, metadata: Any) -> str:
    identity = f"{relative}:{metadata.st_size}:{metadata.st_mtime_ns}"
    return "shelf-" + hashlib.sha256(identity.encode()).hexdigest()[:20] + ".jpg"


def _shelf_cover(book_id: str, relative: str) -> str:
    """Local shelf JPEGs stay on the ECS cache. OSS clients use the original."""
    if oss_storage.public_url_for_relative(
        f"reading/{_ROOT_NAME}/{book_id}/{relative.lstrip('/')}"
    ):
        return relative
    if not settings.media_public_base:
        return relative
    directory = _tapbooks_root() / book_id
    try:
        name = shelf_thumbnail_name(relative, (directory / relative).stat())
        if (directory / name).is_file():
            return name
    except OSError:
        pass
    return relative


def _list_etag(payload: dict[str, Any]) -> str:
    """Validator: catalog version + count + newest built_at + jacket mapping.

    The shelf re-fetches on every open; with an ETag the phone can take a 304
    and skip ~1MB of JSON while still seeing newly uploaded books.
    """
    newest = ""
    covers = hashlib.sha256()
    for row in payload.get("books") or []:
        if not isinstance(row, dict):
            continue
        covers.update(f"{row.get('book_id')}:{row.get('cover_url')}\n".encode())
        built = str(row.get("built_at") or "")
        if built > newest:
            newest = built
    raw = f"{payload.get('version')}:{payload.get('count')}:{newest}:{covers.hexdigest()}"
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]
    return f'"tapbooks-{digest}"'


def _gzip_payload(payload: dict[str, Any], etag: str) -> bytes:
    global _list_gzip_cache
    hit = _list_gzip_cache
    if hit is not None and hit[0] == etag:
        return hit[1]
    raw = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode(
        "utf-8"
    )
    body = gzip.compress(raw, compresslevel=5)
    _list_gzip_cache = (etag, body)
    return body


@router.get("")
async def list_tapbooks(request: Request, response: Response) -> Any:
    global _list_cache_at, _list_cache_payload
    now = time.monotonic()
    if (
        _list_cache_payload is not None
        and (now - _list_cache_at) < _LIST_CACHE_TTL_SEC
    ):
        payload = _list_cache_payload
    else:
        payload = None

    if payload is None:
        catalog = _load_catalog()
        by_id: dict[str, dict[str, Any]] = {}
        for row in catalog.get("books") or []:
            if not isinstance(row, dict):
                continue
            book_id = str(row.get("book_id") or "").strip()
            if not book_id:
                continue
            by_id[book_id] = dict(row)
        for row in _scan_packaged_books(known_ids=set(by_id.keys())):
            book_id = str(row.get("book_id") or "").strip()
            if not book_id:
                continue
            # Catalog wins for metadata; scan fills gaps / new uploads.
            by_id.setdefault(book_id, row)
        books = []
        for book_id in sorted(by_id.keys()):
            item = by_id[book_id]
            if not str(item.get("raz_level") or "").strip():
                inferred = _raz_level_from_book_id(book_id)
                if inferred:
                    item["raz_level"] = inferred
            if not str(item.get("series") or "").strip() and book_id.lower().startswith(
                "raz-"
            ):
                item["series"] = "RAZ"
            cover_rel = _cover_relpath_for(
                book_id,
                str(item.get("cover_relpath") or item.get("cover") or "cover.jpg"),
            )
            item["cover_url"] = _public_book_url(
                book_id, _shelf_cover(book_id, cover_rel), shelf=True
            )
            item.setdefault("book_json_url", _public_book_url(book_id, "book.json"))
            books.append(item)
        payload = {
            "version": catalog.get("version", 1),
            "count": len(books),
            "books": books,
        }
        _list_cache_at = now
        _list_cache_payload = payload

    etag = _list_etag(payload)
    cache_headers = {"ETag": etag, "Cache-Control": "private, max-age=60"}
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=cache_headers)
    if "gzip" in (request.headers.get("accept-encoding") or "").lower():
        # 只在这个大包上做压缩：全局 gzip 中间件会把视频流也压掉，
        # 破坏 Range/Content-Length（已踩过）。
        body = _gzip_payload(payload, etag)
        return Response(
            content=body,
            media_type="application/json",
            headers={
                **cache_headers,
                "Content-Encoding": "gzip",
                "Vary": "Accept-Encoding",
            },
        )
    for key, value in cache_headers.items():
        response.headers[key] = value
    return payload


@router.get("/{book_id}")
async def get_tapbook(book_id: str, request: Request) -> Response:
    catalog = _load_catalog()
    raw = next(
        (
            row
            for row in catalog.get("books") or []
            if isinstance(row, dict) and row.get("book_id") == book_id
        ),
        {"book_id": book_id},
    )
    # Include resolved media URLs in the validator so a newly discovered
    # cover.jpg replaces a page-image fallback even when book.json is unchanged.
    encoded = json.dumps(
        _enrich_book(raw), ensure_ascii=False, separators=(",", ":")
    ).encode("utf-8")
    etag = f'W/"tapbook-{hashlib.sha256(encoded).hexdigest()[:20]}"'
    headers = {
        "ETag": etag,
        "Cache-Control": "private, max-age=300",
        "Vary": "Accept-Encoding",
    }
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers=headers)
    encodings = request.headers.get("accept-encoding", "").lower().split(",")
    if "gzip" in (value.strip() for value in encodings):
        encoded = gzip.compress(encoded, compresslevel=5)
        headers["Content-Encoding"] = "gzip"
    return Response(content=encoded, media_type="application/json", headers=headers)


class PageVisionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    page_index: int = Field(strict=True, ge=0)


async def _illustration_source(
    book_id: str, index: int, user_id: int, *, prepared: bool,
) -> tuple[Path, Any]:
    if not tapbook_vision.admit(user_id, prepared=prepared):
        raise HTTPException(429, "请稍后再看图", headers={"Retry-After": "60"})
    directory = _book_dir(book_id)
    if (directory / "book.json").is_symlink():
        raise HTTPException(404, "绘本数据缺失")
    book = await asyncio.to_thread(_load_book_json, book_id)
    pages = [page for page in book.get("pages") or [] if isinstance(page, dict)]
    if index >= len(pages):
        raise HTTPException(404, "绘本页不存在")
    return directory, pages[index].get("image")


@router.post("/{book_id}/prepared")
async def prepared_picture_lesson(
    book_id: str,
    body: PageVisionRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    """Read-only even on a miss. Never acquire a provider slot or reserve quota."""
    user_id = int(user.id)
    await db.commit()
    directory, image = await _illustration_source(book_id, body.page_index, user_id, prepared=True)
    rows = await asyncio.to_thread(tapbook_prepared.cached_page, directory, image)
    return {"page_index": body.page_index, "observations": rows}


@router.post("/{book_id}/vision")
async def tapbook_page_vision(
    book_id: str,
    body: PageVisionRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    """An explicit picture request may start analysis if the shared cache misses."""
    user_id = int(user.id)
    await db.commit()
    directory, image = await _illustration_source(book_id, body.page_index, user_id, prepared=False)
    observations = await tapbook_vision.observe(directory, image, user_id=user_id)
    rows = await asyncio.to_thread(tapbook_prepared.attach, observations)
    return {"page_index": body.page_index, "observations": rows}
