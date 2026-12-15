"""HTTP API for ECS-hosted content audio/video (any allowed namespace)."""

from __future__ import annotations

import hashlib
import secrets
import json
import mimetypes
import shutil
import subprocess
import tempfile
import threading
import time
from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, Request, UploadFile, status
from fastapi.responses import RedirectResponse, Response, StreamingResponse

from app.deps import can_replace_media, get_current_user, require_media_publisher
from app.models import User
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


_EXISTS_TTL_SECONDS = 300.0
# A confirmed-missing object is remembered far longer than a hit: absent
# subtitle probes used to cost an OSS round trip every 5 minutes, tens of
# thousands of times a day. Hits keep the short TTL so new uploads play soon;
# a backfill shows up within this window.
_MISS_TTL_SECONDS = 6 * 3600.0
_EXISTS_CACHE: dict[str, tuple[float, bool]] = {}
_LENGTH_CACHE: dict[str, tuple[float, int]] = {}


def _exists_cache_ttl(found: bool) -> float:
    return _EXISTS_TTL_SECONDS if found else _MISS_TTL_SECONDS


def _cached_exists(rel: str) -> bool:
    """Players hit redirect/HEAD repeatedly (per range, per seek, per re-open).

    Each miss costs an OSS round trip before the 302, so re-checking the same
    object on every request adds latency to playback start and mid-play seeks.
    """
    now = time.monotonic()
    hit = _EXISTS_CACHE.get(rel)
    if hit and now - hit[0] < _exists_cache_ttl(hit[1]):
        return hit[1]
    try:
        exists = bool(oss_storage.object_exists(rel))
    except oss_storage.OssTemporarilyUnavailable as exc:
        # Account/credential level failure (e.g. 403 UserDisable): never cache it
        # as "missing" and never let it surface as 500 — players show a clear
        # retryable error instead.
        raise HTTPException(
            status_code=503,
            detail="对象存储暂不可用，请稍后重试",
            headers={"Retry-After": "30"},
        ) from exc
    _EXISTS_CACHE[rel] = (now, exists)
    if len(_EXISTS_CACHE) > 4096:
        for key in list(_EXISTS_CACHE)[:1024]:
            _EXISTS_CACHE.pop(key, None)
    return exists


def _cached_length(rel: str) -> int | None:
    now = time.monotonic()
    hit = _LENGTH_CACHE.get(rel)
    if hit and now - hit[0] < _exists_cache_ttl(bool(hit[1])):
        return hit[1] or None
    length = oss_storage.object_content_length(rel)
    _LENGTH_CACHE[rel] = (now, int(length) if length is not None else 0)
    if len(_LENGTH_CACHE) > 4096:
        for key in list(_LENGTH_CACHE)[:1024]:
            _LENGTH_CACHE.pop(key, None)
    return length


def _redirect_to_oss(rel: str) -> RedirectResponse:
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    if not _cached_exists(safe):
        raise HTTPException(status_code=404, detail="object not found")
    url = oss_storage.public_url_for_relative(safe)
    if not url:
        raise HTTPException(status_code=503, detail="unable to sign URL")
    # Media players reuse the redirect within one session; the signed URL
    # stays valid for hours, so let clients keep it briefly instead of
    # re-entering ECS for every range request.
    return RedirectResponse(
        url,
        status_code=status.HTTP_302_FOUND,
        headers={"Cache-Control": "private, max-age=600"},
    )


def _head_oss_metadata(rel: str) -> Response:
    """Answer media_kit/libmpv HEAD probes on the API URL.

    Aliyun V4 signatures are method-scoped: a GET-signed Location returns 403
    on HEAD. Video/audio GET is proxied (see ``_stream_oss_media``) so the
    player never needs to HEAD the signed OSS URL.
    """
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    length = _cached_length(safe)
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



# Video/audio AND cover images must stream: Android NetworkImage follows a
# 302 to a GET-signed OSS URL, then often HEADs / hits force-download and
# paints a blank tile (same class of failure as media_kit on mp4). Softsubs
# stay on cheap 302 below.
_STREAM_SUFFIXES = (
    ".mp4",
    ".m4a",
    ".mp3",
    ".aac",
    ".wav",
    ".webm",
    ".mov",
    ".m3u8",
    ".ts",
    ".jpg",
    ".jpeg",
    ".png",
    ".webp",
)


def _parse_byte_range(range_header: str | None, length: int) -> tuple[int, int] | None:
    """Return inclusive (start, end) or None for a full-entity response."""
    if not range_header or length <= 0:
        return None
    value = range_header.strip()
    if not value.lower().startswith("bytes="):
        return None
    spec = value.split("=", 1)[1].strip()
    if "," in spec:
        # Multipart ranges are uncommon for media players; serve whole entity.
        return None
    start_s, _, end_s = spec.partition("-")
    try:
        if start_s == "":
            # suffix bytes: bytes=-500
            suffix = int(end_s)
            if suffix <= 0:
                return None
            start = max(0, length - suffix)
            end = length - 1
        else:
            start = int(start_s)
            end = int(end_s) if end_s else (length - 1)
    except ValueError:
        return None
    if start < 0 or start >= length or end < start:
        return None
    end = min(end, length - 1)
    return start, end


_IMAGE_SUFFIXES = (".jpg", ".jpeg", ".png", ".webp")
_SMALL_IMAGE_MAX_BYTES = 1_000_000


def _stream_oss_media(rel: str, request: Request) -> Response:
    """Proxy OSS bytes with Range so media_kit never HEADs a GET-signed URL.

    Doubao root cause: GET oss-redirect → 302 → signed OSS URL; media_kit then
    HEADs that Location and Aliyun returns 403 (signature is method-scoped).
    Keep HEAD metadata on this path and stream GET/Range from ECS→OSS.

    Small cover images are buffered and returned with a long public
    Cache-Control so nginx / the phone can reuse them (bucket force-download
    makes signed OSS 302 unusable for NetworkImage).
    """
    safe = _safe_oss_relative(rel)
    if not oss_storage.oss_configured():
        raise HTTPException(status_code=503, detail="OSS not configured")
    length = _cached_length(safe)
    if length is None:
        raise HTTPException(status_code=404, detail="object not found")
    length = int(length)
    ctype = mimetypes.guess_type(safe)[0] or "application/octet-stream"
    is_image = safe.lower().endswith(_IMAGE_SUFFIXES)
    cache_control = (
        "public, max-age=604800" if is_image else "private, max-age=60"
    )
    byte_range = _parse_byte_range(request.headers.get("range"), length)
    if byte_range is None:
        if is_image and 0 < length <= _SMALL_IMAGE_MAX_BYTES:
            body = b"".join(oss_storage.open_object_stream(safe))
            return Response(
                content=body,
                status_code=200,
                media_type=ctype,
                headers={
                    "Content-Length": str(len(body)),
                    "Accept-Ranges": "bytes",
                    "Cache-Control": cache_control,
                },
            )
        stream = oss_storage.open_object_stream(safe)
        return StreamingResponse(
            stream,
            status_code=200,
            media_type=ctype,
            headers={
                "Content-Length": str(length),
                "Accept-Ranges": "bytes",
                "Cache-Control": cache_control,
            },
        )
    start, end = byte_range
    stream = oss_storage.open_object_stream(safe, byte_start=start, byte_end=end)
    return StreamingResponse(
        stream,
        status_code=206,
        media_type=ctype,
        headers={
            "Content-Length": str(end - start + 1),
            "Content-Range": f"bytes {start}-{end}/{length}",
            "Accept-Ranges": "bytes",
            "Cache-Control": cache_control,
        },
    )


@router.get("/drama-covers")
async def drama_covers_status() -> dict:
    """List curated US-drama posters cached under misc/drama-covers on ECS."""
    return drama_covers_svc.status_summary()


@router.get("/oss-redirect")
async def oss_media_redirect(
    request: Request,
    rel: str = _OSS_REDIRECT_REL_QUERY,
) -> Response:
    """Stream video/audio/covers (Range) or 302 light text assets to OSS.

    Video/audio/images must not 302: clients follow Location then HEAD the
    GET-signed URL → 403 (or force-download breaks NetworkImage). Softsubs
    (.srt/.vtt/…) stay on cheap 302.
    """
    safe = _safe_oss_relative(rel)
    if safe.lower().endswith(_STREAM_SUFFIXES):
        return _stream_oss_media(safe, request)
    return _redirect_to_oss(rel)


@router.head("/oss-redirect")
async def oss_media_redirect_head(
    rel: str = _OSS_REDIRECT_REL_QUERY,
) -> Response:
    """HEAD probe for players; see ``_head_oss_metadata``."""
    return _head_oss_metadata(rel)


@router.get("/oss/{rel:path}")
async def oss_media_redirect_by_path(request: Request, rel: str) -> Response:
    """Path form of oss-redirect; nginx falls back here for missing /media/…"""
    safe = _safe_oss_relative(rel)
    if safe.lower().endswith(_STREAM_SUFFIXES):
        return _stream_oss_media(safe, request)
    return _redirect_to_oss(rel)


@router.head("/oss/{rel:path}")
async def oss_media_redirect_by_path_head(rel: str) -> Response:
    """HEAD probe for the path-form redirect (nginx /media fallback)."""
    return _head_oss_metadata(rel)

_FRAME_LOCKS: dict[str, threading.Lock] = {}
_FRAME_LOCK = threading.Lock()


def _frame_lock(key: str) -> threading.Lock:
    with _FRAME_LOCK:
        lock = _FRAME_LOCKS.get(key)
        if lock is None:
            lock = threading.Lock()
            _FRAME_LOCKS[key] = lock
        return lock


@router.get("/frame-cover")
async def frame_cover(
    request: Request,
    rel: str = Query(..., max_length=512, description="video object rel path"),
    t: float = Query(2.0, ge=0.0, le=600.0, description="seek seconds"),
    w: int = Query(640, ge=160, le=1280, description="output width"),
) -> Response:
    """Cover derived from the video's own first frame.

    Chinese networks cannot load YouTube thumbnails (``i.ytimg.com``), so feeds
    that used to hotlink them showed empty covers. Render a frame from the
    OSS-hosted mp4 once, cache it under ``covers/frames/``, then stream the
    JPEG through this API (no 302 to a GET-signed OSS URL).
    """
    safe = _safe_oss_relative(rel)
    if not safe or not safe.lower().endswith((".mp4", ".mov", ".webm")):
        raise HTTPException(status_code=404, detail="unsupported rel")
    key = f"covers/frames/{hashlib.sha1(f'{safe}|{w}'.encode()).hexdigest()[:20]}.jpg"
    if oss_storage.object_exists(key):
        return _stream_oss_media(key, request)
    source = oss_storage.public_url_for_relative(safe)
    if not source:
        raise HTTPException(status_code=503, detail="oss not configured")
    lock = _frame_lock(key)
    if not lock.acquire(timeout=20):
        raise HTTPException(status_code=429, detail="cover busy")
    try:
        if oss_storage.object_exists(key):
            return _stream_oss_media(key, request)
        with tempfile.TemporaryDirectory() as bucket:
            out = Path(bucket) / "frame.jpg"
            cmd = [
                "ffmpeg",
                "-hide_banner",
                "-loglevel",
                "error",
                "-y",
                "-ss",
                str(max(0.0, float(t))),
                "-i",
                source,
                "-frames:v",
                "1",
                "-vf",
                f"scale={int(w)}:-2",
                "-q:v",
                "4",
                str(out),
            ]
            try:
                subprocess.run(cmd, check=True, timeout=25)
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, FileNotFoundError) as exc:
                raise HTTPException(status_code=502, detail=f"frame extract failed: {exc}") from exc
            if not out.exists() or out.stat().st_size == 0:
                raise HTTPException(status_code=502, detail="empty frame")
            oss_storage.put_file(key, out, content_type="image/jpeg")
    finally:
        lock.release()
    return _stream_oss_media(key, request)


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


_NORMALIZE_VIDEO_SUFFIXES = (".mp4", ".mov", ".m4v", ".webm", ".mkv")


def _normalize_upload_video(data: bytes, filename: str) -> tuple[bytes, str]:
    """Encode uploaded video to H.264 ≤540p + faststart before storing.

    Rule: every video that reaches OSS must play smooth on phones (AV1 sources
    fall back to software decode and stutter). Keep the original when ffmpeg is
    unavailable or the clip is already compliant.
    """
    if not filename.lower().endswith(_NORMALIZE_VIDEO_SUFFIXES):
        return data, filename
    if shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None:
        return data, filename
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / "src"
        dst = Path(tmp) / "out.mp4"
        src.write_bytes(data)
        try:
            probe = subprocess.run(
                ["ffprobe", "-v", "error", "-select_streams", "v:0",
                 "-show_entries", "stream=codec_name,height,bit_rate",
                 "-show_entries", "format=bit_rate", "-of", "json", str(src)],
                capture_output=True, text=True, timeout=60,
            )
            info = json.loads(probe.stdout or "{}")
            stream = (info.get("streams") or [{}])[0]
            fmt = info.get("format") or {}
            kbps = int(stream.get("bit_rate") or fmt.get("bit_rate") or 0) // 1000
            codec = str(stream.get("codec_name") or "")
            height = int(stream.get("height") or 0)
            if codec == "h264" and height <= 540 and kbps <= 900:
                return data, filename
            subprocess.run(
                ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(src),
                 "-vf", "scale=-2:'min(540,ih)'",
                 "-c:v", "libx264", "-preset", "veryfast", "-crf", "24",
                 "-maxrate", "800k", "-bufsize", "1600k", "-pix_fmt", "yuv420p",
                 "-c:a", "aac", "-b:a", "96k", "-ac", "2",
                 "-movflags", "+faststart", str(dst)],
                check=True, timeout=1800,
            )
            out = dst.read_bytes()
            if not out:
                return data, filename
            stem = Path(filename).stem
            return out, f"{stem}.mp4"
        except Exception:  # noqa: BLE001
            return data, filename


@router.post("/upload")
async def media_upload(
    user: User = Depends(get_current_user),
    file: UploadFile = File(...),
    book_id: str = Form(...),
    key: str = Form(...),
    namespace: str = Form("reading"),
) -> dict:
    create_only = False
    # Never honor client-supplied paths for learner contributions.
    ext = Path(file.filename or "").suffix.lower()
    if namespace == "oral" and book_id.startswith("user_") and key.startswith("shadow_"):
        if ext not in {".m4a", ".wav"}:
            raise HTTPException(415, "不支持的跟读格式")
        book_id, key = f"user_{user.id}", "shadow_" + secrets.token_hex(16)
        limit = 32 * 1024 * 1024
    elif namespace == "misc" and book_id.startswith("user_") and key.startswith("feedback_"):
        if ext not in {".png", ".jpg", ".jpeg", ".webp"}:
            raise HTTPException(415, "不支持的图片格式")
        book_id, key = f"user_{user.id}", "feedback_" + secrets.token_hex(16)
        limit = 10 * 1024 * 1024
    else:
        require_media_publisher(user)
        create_only = not can_replace_media(user)
        limit = 256 * 1024 * 1024
    if file.size is not None and file.size > limit:
        raise HTTPException(413, "文件过大")
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(413, "文件过大")
    data, filename = _normalize_upload_video(data, file.filename or "clip.bin")
    try:
        return cm.save_upload(
            namespace=namespace,
            book_id=book_id,
            key=key,
            filename=filename,
            create_only=create_only,
            data=data,
        )
    except FileExistsError as exc:
        raise HTTPException(409, "教材已存在，请更换文件标识或联系发布者") from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
