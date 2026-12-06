"""HTTP API for ECS-hosted content audio/video (any allowed namespace)."""

from __future__ import annotations

import mimetypes

from fastapi import APIRouter, File, Form, HTTPException, Query, UploadFile, status
from fastapi.responses import RedirectResponse, Response

from app.services import content_media as cm
from app.services import drama_covers as drama_covers_svc
from app.services import oss_storage

router = APIRouter(prefix="/content/media", tags=["content-media"])

# Media namespaces published to OSS (see rules/media-on-ecs) plus catalog
# side trees for subtitles / covers. Job SQLite and other blobs stay blocked
# by the extension allowlist below.
_OSS_REDIRECT_PREFIXES = (
    "foundation/",
    "reading/",
    "oral/",
    "course/",
    "misc/",
    "exam/",
    "subtitles/",
    "covers/",
    "videos/",
)

_OSS_REDIRECT_SUFFIXES = (
    ".mp4",
    ".m4a",
    ".mp3",
    ".aac",
    ".wav",
    ".webm",
    ".mov",
    ".m3u8",
    ".ts",
    ".srt",
    ".vtt",
    ".ass",
    ".json",
    ".jpg",
    ".jpeg",
    ".png",
    ".webp",
)

_OSS_REDIRECT_REL_QUERY = Query(
    ...,
    min_length=8,
    max_length=400,
    description="OSS-relative path, e.g. misc/word_clips/samples/bob/{id}.mp4",
)


def _safe_oss_relative(rel: str) -> str:
    value = (rel or "").strip().lstrip("/")
    if not value or ".." in value.split("/"):
        raise HTTPException(status_code=400, detail="invalid rel")
    if not value.startswith(_OSS_REDIRECT_PREFIXES):
        raise HTTPException(status_code=400, detail="rel not allowed")
    if not value.lower().endswith(_OSS_REDIRECT_SUFFIXES):
        raise HTTPException(status_code=400, detail="rel type not allowed")
    return value


def _redirect_to_oss(rel: str) -> RedirectResponse:
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    if not oss_storage.object_exists(safe):
        raise HTTPException(status_code=404, detail="object not found")
    url = oss_storage.public_url_for_relative(safe)
    if not url:
        raise HTTPException(status_code=503, detail="unable to sign URL")
    return RedirectResponse(url, status_code=status.HTTP_302_FOUND)


def _head_oss_metadata(rel: str) -> Response:
    """Answer media_kit/libmpv HEAD probes without following a GET-signed URL.

    Aliyun V4 signatures are method-scoped: a GET-signed Location returns 403
    on HEAD, so players that probe first never start. Return size/type here
    and keep the GET handler as a 302 to the signed object URL.
    """
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    length = oss_storage.object_content_length(safe)
    if length is None:
        raise HTTPException(status_code=404, detail="object not found")
    ctype = mimetypes.guess_type(safe)[0] or "application/octet-stream"
    return Response(
        status_code=200,
        headers={
            "Content-Type": ctype,
            "Content-Length": str(max(0, int(length))),
            "Accept-Ranges": "bytes",
            "Cache-Control": "private, max-age=60",
        },
    )


@router.get("/drama-covers")
async def drama_covers_status() -> dict:
    """List curated US-drama posters cached under misc/drama-covers on ECS."""
    return drama_covers_svc.status_summary()


@router.get("/oss-redirect")
async def oss_media_redirect(
    rel: str = _OSS_REDIRECT_REL_QUERY,
) -> RedirectResponse:
    """302 to a fresh public/signed OSS URL (private bucket safe for players)."""
    return _redirect_to_oss(rel)


@router.head("/oss-redirect")
async def oss_media_redirect_head(
    rel: str = _OSS_REDIRECT_REL_QUERY,
) -> Response:
    """HEAD probe for players; see ``_head_oss_metadata``."""
    return _head_oss_metadata(rel)


@router.get("/oss/{rel:path}")
async def oss_media_redirect_by_path(rel: str) -> RedirectResponse:
    """Path form of oss-redirect; nginx falls back here for missing /media/…"""
    return _redirect_to_oss(rel)


@router.head("/oss/{rel:path}")
async def oss_media_redirect_by_path_head(rel: str) -> Response:
    """HEAD probe for the path-form redirect (nginx /media fallback)."""
    return _head_oss_metadata(rel)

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
