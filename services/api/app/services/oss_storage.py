"""Aliyun OSS blob store for AcquireEnglish media (audio/video/docs).

When ``settings.oss_enabled`` is true, media blobs are stored under
``{oss_key_prefix}/{relative_path}`` (relative to ``media_cache_dir``).
Public playback URLs prefer ``oss_public_base`` so clients stream from OSS
directly; nginx ``/media/`` can still 302/proxy for legacy URLs.

Job SQLite files (``*.sqlite3``) stay on the ECS disk — never upload those.
"""

from __future__ import annotations

import logging
import mimetypes
from functools import lru_cache
from pathlib import Path, PurePosixPath
from typing import Iterable

from app.config import settings

logger = logging.getLogger(__name__)

_IMMUTABLE_CACHE_CONTROL = "public, max-age=31536000, immutable"

# Do not migrate volatile job DBs / lock files onto object storage.
_SKIP_NAME_SUFFIXES = (".sqlite3", ".sqlite3-journal", ".sqlite3-wal", ".sqlite3-shm")
_SKIP_NAME_EXACT = frozenset({".ds_store", "thumbs.db"})


def oss_configured() -> bool:
    return bool(
        settings.oss_enabled
        and (settings.oss_bucket or "").strip()
        and (settings.oss_endpoint or "").strip()
        and (settings.oss_access_key_id or "").strip()
        and (settings.oss_access_key_secret or "").strip()
    )


def should_skip_local_path(path: Path) -> bool:
    name = path.name.lower()
    if name in _SKIP_NAME_EXACT:
        return True
    return any(name.endswith(suf) for suf in _SKIP_NAME_SUFFIXES)


def object_key_for_relative(relative: str) -> str:
    """Map a media-cache-relative path to an OSS object key."""
    rel = PurePosixPath(str(relative or "").replace("\\", "/").lstrip("/"))
    prefix = (settings.oss_key_prefix or "media").strip().strip("/")
    if not str(rel) or str(rel) == ".":
        return prefix
    return f"{prefix}/{rel.as_posix()}"


def public_url_for_relative(
    relative: str,
    *,
    image_process: str | None = None,
) -> str | None:
    """Absolute playback URL (public/CDN or short-lived V4 signed URL).

    ``image_process`` is an Aliyun image style such as
    ``image/resize,m_lfit,w_420``. It is part of the signed query when the
    bucket is private, so the phone still downloads the processed JPEG.
    """
    if not oss_configured():
        return None
    base = (settings.oss_public_base or "").rstrip("/")
    if not base:
        # Virtual-host style default: https://{bucket}.{endpoint}/{key}
        endpoint = settings.oss_endpoint.strip()
        endpoint = endpoint.removeprefix("https://").removeprefix("http://")
        base = f"https://{settings.oss_bucket.strip()}.{endpoint}"
    key = object_key_for_relative(relative)
    process = (image_process or "").strip()
    if settings.oss_public_read:
        url = f"{base}/{key}"
        if process:
            return f"{url}?x-oss-process={process}"
        return url
    ttl = max(300, int(settings.oss_signed_url_ttl_seconds or 21600))
    # Prefer inline over bucket force-download. Do not override
    # response-content-type here: Aliyun returns 400 on Range requests when
    # that override is signed into the URL (breaks media_kit seeking).
    params: dict[str, str] = {}
    ctype = mimetypes.guess_type(relative)[0] or ""
    if ctype.startswith(("video/", "audio/", "image/")) or relative.lower().endswith(
        (".srt", ".vtt", ".ass")
    ):
        params["response-content-disposition"] = "inline"
    if process:
        params["x-oss-process"] = process
    return _public_bucket().sign_url(
        "GET",
        key,
        ttl,
        params=params or None,
        slash_safe=True,
    )


def _normalized_endpoint(value: str) -> str:
    endpoint = value.strip()
    if not endpoint.startswith("http://") and not endpoint.startswith("https://"):
        endpoint = f"https://{endpoint}"
    return endpoint


def _auth_and_region():
    import oss2

    auth = oss2.AuthV4(
        settings.oss_access_key_id.strip(),
        settings.oss_access_key_secret.strip(),
    )
    region = (settings.oss_region or "").strip()
    if not region:
        # oss-cn-guangzhou.aliyuncs.com -> cn-guangzhou
        host = settings.oss_endpoint.strip()
        host = host.removeprefix("https://").removeprefix("http://")
        region = host.split(".", 1)[0].removeprefix("oss-")
    return auth, region


def _endpoint_host(value: str) -> str:
    host = (value or "").strip()
    return host.removeprefix("https://").removeprefix("http://").split("/", 1)[0]


def _tcp_reachable(host: str, port: int = 443, timeout: float = 2.0) -> bool:
    """True when TCP connect succeeds quickly (used to avoid hung internal OSS)."""
    import socket

    host = _endpoint_host(host)
    if not host:
        return False
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError:
        return False
    for family, socktype, proto, _canon, sockaddr in infos:
        try:
            with socket.socket(family, socktype, proto) as sock:
                sock.settimeout(timeout)
                sock.connect(sockaddr)
                return True
        except OSError:
            continue
    return False


@lru_cache(maxsize=1)
def _resolved_server_endpoint() -> str:
    """Prefer VPC internal Put/Get/HEAD; fall back to public if unreachable.

    Aliyun OSS internal VIPs live in 100.64/10. Tailscale also claims that
    CGNAT range — if internal TCP fails, keep using the public endpoint so
    media uploads do not hang for ``connect_timeout`` seconds.
    """
    public = (settings.oss_endpoint or "").strip()
    internal = (settings.oss_internal_endpoint or "").strip()
    if not internal:
        return public
    if _endpoint_host(internal) == _endpoint_host(public):
        return public
    if _tcp_reachable(internal, timeout=2.0):
        logger.info("OSS server transport: internal endpoint %s", internal)
        return internal
    logger.warning(
        "OSS internal endpoint %s is unreachable from this host "
        "(often Tailscale CGNAT 100.64/10 hijacking Aliyun VIP); "
        "falling back to public endpoint %s",
        internal,
        public,
    )
    return public


def _server_endpoint() -> str:
    """Endpoint for ECS↔OSS Put/Get/HEAD (prefer reachable VPC internal)."""
    return _resolved_server_endpoint() or (settings.oss_endpoint or "").strip()


def using_internal_endpoint() -> bool:
    host = _endpoint_host(_server_endpoint())
    return "-internal." in host or host.endswith("-internal.aliyuncs.com")


@lru_cache(maxsize=1)
def _bucket():
    import oss2

    auth, region = _auth_and_region()
    endpoint = _normalized_endpoint(_server_endpoint())
    # Prefer a modest connect timeout so a bad route fails fast; transfers
    # still use the SDK's longer read timeouts for multi-GB parts.
    return oss2.Bucket(
        auth,
        endpoint,
        settings.oss_bucket.strip(),
        region=region,
        connect_timeout=30,
    )


@lru_cache(maxsize=1)
def _public_bucket():
    import oss2

    auth, region = _auth_and_region()
    endpoint = _normalized_endpoint(settings.oss_endpoint)
    return oss2.Bucket(
        auth,
        endpoint,
        settings.oss_bucket.strip(),
        region=region,
        connect_timeout=120,
    )


def object_headers(relative: str, content_type: str | None = None) -> dict[str, str]:
    """Metadata shared by uploads and migration for direct stream playback."""
    headers = {"Cache-Control": _IMMUTABLE_CACHE_CONTROL}
    ctype = content_type or mimetypes.guess_type(relative)[0]
    if ctype:
        headers["Content-Type"] = ctype
    return headers


def clear_bucket_cache() -> None:
    _resolved_server_endpoint.cache_clear()
    _bucket.cache_clear()
    _public_bucket.cache_clear()


def put_bytes(relative: str, data: bytes, *, content_type: str | None = None) -> str:
    """Upload bytes; return object key."""
    if not oss_configured():
        raise RuntimeError("OSS is not configured")
    key = object_key_for_relative(relative)
    headers = object_headers(relative, content_type)
    _bucket().put_object(key, data, headers=headers)
    return key


def get_bytes(relative: str) -> bytes:
    """Download object bytes from OSS."""
    if not oss_configured():
        raise RuntimeError("OSS is not configured")
    key = object_key_for_relative(relative)
    result = _bucket().get_object(key)
    return result.read()


def open_object_stream(
    relative: str,
    *,
    byte_start: int | None = None,
    byte_end: int | None = None,
):
    """Open a readable OSS object stream, optionally limited to a byte range.

    ``byte_end`` is inclusive (HTTP Range / oss2 convention).
    """
    if not oss_configured():
        raise RuntimeError("OSS is not configured")
    key = object_key_for_relative(relative)
    if byte_start is None and byte_end is None:
        return _bucket().get_object(key)
    start = int(byte_start or 0)
    if byte_end is None:
        return _bucket().get_object(key, byte_range=(start, None))
    return _bucket().get_object(key, byte_range=(start, int(byte_end)))


def put_file(relative: str, local_path: Path, *, content_type: str | None = None) -> str:
    if not oss_configured():
        raise RuntimeError("OSS is not configured")
    key = object_key_for_relative(relative)
    headers = object_headers(relative, content_type)
    if local_path.stat().st_size >= 8 * 1024 * 1024:
        # Saturate the ECS↔OSS link and retain multipart checkpoints when a
        # multi-GB migration is interrupted.
        import oss2

        # Public uplink: keep concurrency low (timeouts on small ECS NICs).
        # Same-region internal endpoint: raise threads — no public egress fee.
        threads = 6 if using_internal_endpoint() else 2
        oss2.resumable_upload(
            _bucket(),
            key,
            str(local_path),
            headers=headers,
            multipart_threshold=8 * 1024 * 1024,
            part_size=16 * 1024 * 1024,
            num_threads=threads,
        )
    else:
        _bucket().put_object_from_file(key, str(local_path), headers=headers)
    return key


class OssTemporarilyUnavailable(RuntimeError):
    """OSS answered with an account/credential error (not a missing object).

    Seen in production: ``403 UserDisable`` while the Aliyun account was briefly
    restricted. Treating that as "object absent" poisoned the existence cache and
    turned every play request into a 500, so callers get a distinct signal.
    """


def object_exists(relative: str) -> bool:
    """True/False, or raise [OssTemporarilyUnavailable] on OSS-side errors."""
    if not oss_configured():
        return False
    key = object_key_for_relative(relative)
    try:
        return bool(_bucket().object_exists(key))
    except Exception as exc:  # noqa: BLE001
        status = getattr(exc, "status", None)
        if status == 404:
            return False
        code = ""
        try:
            code = str((getattr(exc, "details", None) or {}).get("Code") or "")
        except Exception:  # noqa: BLE001
            code = ""
        logger.warning("OSS exists() failed for %s: %s %s", key, status, code)
        raise OssTemporarilyUnavailable(f"{status} {code}".strip()) from exc


def object_content_length(relative: str) -> int | None:
    """Return object size in bytes, or None if missing / OSS unset."""
    if not oss_configured():
        return None
    key = object_key_for_relative(relative)
    try:
        meta = _bucket().head_object(key)
    except Exception as exc:  # noqa: BLE001
        # oss2 raises for missing keys; treat as absent without noisy logs.
        status = getattr(exc, "status", None)
        if status in (404, 403):
            return None
        logger.exception("OSS HEAD failed for %s", key)
        return None
    try:
        return int(meta.content_length or 0)
    except (TypeError, ValueError):
        return 0


def delete_object(relative: str) -> None:
    if not oss_configured():
        return
    key = object_key_for_relative(relative)
    try:
        _bucket().delete_object(key)
    except Exception:  # noqa: BLE001
        logger.exception("OSS delete failed for %s", key)


def iter_local_media_files(root: Path) -> Iterable[Path]:
    root = root.expanduser().resolve()
    if not root.is_dir():
        return
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        if should_skip_local_path(path):
            continue
        yield path


def persist_bytes(
    relative: str,
    data: bytes,
    *,
    local_path: Path | None = None,
    content_type: str | None = None,
) -> dict[str, str | int | bool]:
    """Write media bytes to OSS (when enabled) and/or local disk.

    Returns metadata: ``oss_key``, ``local``, ``size``, ``url``.
    """
    wrote_local = False
    if local_path is not None and (
        not oss_configured() or settings.oss_keep_local_cache
    ):
        local_path.parent.mkdir(parents=True, exist_ok=True)
        local_path.write_bytes(data)
        wrote_local = True
    elif local_path is not None and oss_configured() and not settings.oss_keep_local_cache:
        # Still ensure parent exists for any code that opens the path later.
        local_path.parent.mkdir(parents=True, exist_ok=True)

    oss_key = ""
    if oss_configured():
        try:
            oss_key = put_bytes(relative, data, content_type=content_type)
        except Exception as exc:  # noqa: BLE001
            # Account/key outages (e.g. Aliyun UserDisable) must not discard
            # already-synthesized audio when a local cache path is available.
            logger.warning("OSS put failed for %s (%s); keeping local only", relative, exc)
            if local_path is not None and not wrote_local:
                local_path.parent.mkdir(parents=True, exist_ok=True)
                local_path.write_bytes(data)
                wrote_local = True
            if not wrote_local:
                raise
    elif local_path is not None and not wrote_local:
        local_path.parent.mkdir(parents=True, exist_ok=True)
        local_path.write_bytes(data)
        wrote_local = True

    url = ""
    try:
        url = public_url_for_relative(relative) or ""
    except Exception:  # noqa: BLE001
        logger.exception("OSS public URL failed for %s", relative)
    return {
        "relative": relative.replace("\\", "/"),
        "oss_key": oss_key,
        "local": wrote_local,
        "size": len(data),
        "url": url,
    }


def create_media(relative: str, data: bytes, dest: Path) -> None:
    """Create without replacing an existing textbook or falling back on conflict."""
    if dest.exists():
        raise FileExistsError(relative)
    if oss_configured():
        headers = object_headers(relative, None)
        headers["x-oss-forbid-overwrite"] = "true"
        try:
            _bucket().put_object(object_key_for_relative(relative), data, headers=headers)
        except Exception as exc:
            if getattr(exc, "status", None) == 409:
                raise FileExistsError(relative) from exc
            raise
        if not settings.oss_keep_local_cache:
            return
    with dest.open("xb") as stream:
        stream.write(data)
