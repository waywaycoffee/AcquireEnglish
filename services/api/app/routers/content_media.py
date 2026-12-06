"""HTTP API for ECS-hosted content audio/video (any allowed namespace)."""

from __future__ import annotations

from fastapi import APIRouter, File, Form, HTTPException, Query, UploadFile, status
from fastapi.responses import RedirectResponse

from app.services import content_media as cm
from app.services import drama_covers as drama_covers_svc
from app.services import oss_storage

router = APIRouter(prefix="/content/media", tags=["content-media"])

# Word-clip sample tree + other misc teaching media that may live only on OSS.
_OSS_REDIRECT_PREFIXES = (
    "misc/word_clips/",
    "misc/drama-covers/",
    "subtitles/",
)


def _is_drama_hl_rel(value: str) -> bool:
    """Allow short highlight objects: course/{series_slug}/hl/..."""
    parts = value.split("/")
    return (
        len(parts) >= 4
        and parts[0] == "course"
        and bool(parts[1])
        and parts[2] == "hl"
        and ".." not in parts
    )


def _safe_oss_relative(rel: str) -> str:
    value = (rel or "").strip().lstrip("/")
    if not value or ".." in value.split("/"):
        raise HTTPException(status_code=400, detail="invalid rel")
    if value.startswith(_OSS_REDIRECT_PREFIXES) or _is_drama_hl_rel(value):
        return value
    raise HTTPException(status_code=400, detail="rel not allowed")


@router.get("/drama-covers")
async def drama_covers_status() -> dict:
    """List curated US-drama posters cached under misc/drama-covers on ECS."""
    return drama_covers_svc.status_summary()


@router.get("/oss-redirect")
async def oss_media_redirect(
    rel: str = Query(
        ...,
        min_length=8,
        max_length=400,
        description="OSS-relative path, e.g. misc/word_clips/samples/bob/{id}.mp4",
    ),
) -> RedirectResponse:
    """302 to a fresh public/signed OSS URL (private bucket safe for players)."""
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    if not oss_storage.object_exists(safe):
        raise HTTPException(status_code=404, detail="object not found")
    url = oss_storage.public_url_for_relative(safe)
    if not url:
        raise HTTPException(status_code=503, detail="unable to sign URL")
    return RedirectResponse(url, status_code=status.HTTP_302_FOUND)

@router.get("/manifest")
async def media_manifest(
    namespace: str = Query("reading", description="foundation|reading|oral|course|misc"),
    refresh: bool = Query(False),
) -> dict:
    try:
        if refresh:
            return cm.rebuild_manifest(namespace)
        return cm.load_manifest(namespace)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get("/lookup")
async def media_lookup(
    book_id: str = Query(..., min_length=1),
    key: str = Query(..., min_length=1),
    namespace: str = Query("reading"),
) -> dict:
    try:
        item = cm.lookup_item(namespace, book_id, key)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    if item is None:
        raise HTTPException(status_code=404, detail="media not found")
    return item


@router.post("/upload")
async def media_upload(
    file: UploadFile = File(...),
    book_id: str = Form(...),
    key: str = Form(...),
    namespace: str = Form("reading"),
) -> dict:
    data = await file.read()
    try:
        return cm.save_upload(
            namespace=namespace,
            book_id=book_id,
            key=key,
            filename=file.filename or "clip.bin",
            data=data,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
