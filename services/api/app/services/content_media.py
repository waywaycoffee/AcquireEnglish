"""Server-hosted audio/video for the app (never packaged into the mobile APK).

Layout (local cache and/or Aliyun OSS object key)::

    {media_cache_dir|oss:media}/{namespace}/{book_or_pack_id}/{key}.{ext}

Namespaces (examples)::

    foundation  — zero-foundation IPA / phonics demos
    reading     — 爱快阅读 accompanying audio / video
    oral        — oral-coach clips
    course      — course lesson media uploaded by ops

Public URLs::

    Prefer OSS/CDN when configured; else ``{media_public_base}/media/{namespace}/...``.

Clients must resolve playback URLs via the API (manifest / lookup), then stream.
Do not ship ``.mp3`` / ``.mp4`` / ``.m4a`` / ``.webm`` inside ``apps/mobile/assets``.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlparse

from app.config import settings
from app.services import oss_storage

ALLOWED_NAMESPACES = frozenset(
    {"foundation", "reading", "oral", "course", "misc", "exam"}
)

_AUDIO_EXT = {".mp3", ".m4a", ".aac", ".wav", ".ogg", ".opus"}
_VIDEO_EXT = {".mp4", ".webm", ".mov", ".m4v"}
_SUBTITLE_EXT = {".srt", ".vtt"}
_SAFE = re.compile(r"[^a-zA-Z0-9_\-\u4e00-\u9fff]+")
_READING_DEDICATED_ROOTS = frozenset(
    {"ebooks", "k12", "packs", "personal", "source-cache", "textbooks", "tts"}
)


def media_cache_root() -> Path:
    root = Path(settings.media_cache_dir).expanduser()
    root.mkdir(parents=True, exist_ok=True)
    return root


def assert_namespace(namespace: str) -> str:
    ns = (namespace or "").strip().lower()
    if ns not in ALLOWED_NAMESPACES:
        raise ValueError(
            f"unsupported media namespace {namespace!r}; "
            f"allowed: {sorted(ALLOWED_NAMESPACES)}"
        )
    return ns


def namespace_root(namespace: str) -> Path:
    ns = assert_namespace(namespace)
    root = media_cache_root() / ns
    root.mkdir(parents=True, exist_ok=True)
    return root


def manifest_path(namespace: str) -> Path:
    return namespace_root(namespace) / "manifest.json"


def sanitize_segment(raw: str, *, fallback: str = "item") -> str:
    text = (raw or "").strip().lower()
    text = _SAFE.sub("-", text).strip("-")
    return text or fallback


def public_url(
    namespace: str,
    relative: str,
    *,
    image_process: str | None = None,
) -> str:
    rel = relative.lstrip("/")
    ns = assert_namespace(namespace)
    cache_rel = f"{ns}/{rel}"
    oss_url = oss_storage.public_url_for_relative(
        cache_rel, image_process=image_process
    )
    if oss_url:
        return oss_url
    base = (settings.media_public_base or "").rstrip("/")
    if base:
        return f"{base}/media/{ns}/{rel}"
    return f"/media/{ns}/{rel}"


def _scan_items(namespace: str) -> list[dict[str, Any]]:
    root = namespace_root(namespace)
    by_key: dict[tuple[str, str], dict[str, Any]] = {}
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        if path.name == "manifest.json":
            continue
        ext = path.suffix.lower()
        if ext not in _AUDIO_EXT and ext not in _VIDEO_EXT:
            continue
        try:
            rel = path.relative_to(root)
        except ValueError:
            continue
        parts = rel.parts
        if len(parts) < 2:
            continue
        # Dedicated reading APIs own these potentially huge trees. Including
        # them here made a manifest request sign 19k URLs on the API event loop.
        if namespace == "reading" and parts[0] in _READING_DEDICATED_ROOTS:
            continue
        if parts[0].startswith("user_"):
            continue
        book_id = parts[0]
        key = path.stem
        entry = by_key.setdefault(
            (book_id, key),
            {
                "book_id": book_id,
                "key": key,
                "audio_url": None,
                "video_url": None,
            },
        )
        url = public_url(namespace, rel.as_posix())
        if ext in _AUDIO_EXT:
            entry["audio_url"] = url
        else:
            entry["video_url"] = url
    return [by_key[k] for k in sorted(by_key.keys())]


def rebuild_manifest(namespace: str) -> dict[str, Any]:
    items = _scan_items(namespace)
    payload = {
        "version": 1,
        "namespace": assert_namespace(namespace),
        "count": len(items),
        "base_url": (settings.media_public_base or "").rstrip("/") or None,
        "items": items,
    }
    path = manifest_path(namespace)
    path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    return payload


def _refresh_oss_urls(payload: dict[str, Any]) -> dict[str, Any]:
    """Replace stale private-OSS signatures whenever a manifest is read."""
    if not oss_storage.oss_configured() or settings.oss_public_read:
        return payload
    prefix = f"/{(settings.oss_key_prefix or 'media').strip().strip('/')}/"
    items = payload.get("items", [])
    if payload.get("namespace") == "reading":
        items = [
            item
            for item in items
            if not isinstance(item, dict)
            or str(item.get("book_id") or "") not in _READING_DEDICATED_ROOTS
        ]
        payload["items"] = items
        payload["count"] = len(items)
    for item in items:
        if not isinstance(item, dict):
            continue
        for field in ("audio_url", "video_url"):
            raw = str(item.get(field) or "").strip()
            if not raw:
                continue
            path = unquote(urlparse(raw).path)
            marker = path.find(prefix)
            if marker < 0:
                continue
            relative = path[marker + len(prefix) :]
            item[field] = oss_storage.public_url_for_relative(relative)
    return payload


def load_manifest(namespace: str) -> dict[str, Any]:
    path = manifest_path(namespace)
    if not path.is_file():
        return rebuild_manifest(namespace)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("items"), list):
            data.setdefault("namespace", assert_namespace(namespace))
            data["items"] = [item for item in data["items"]
                             if not str(item.get("book_id", "")).startswith("user_")]
            data["count"] = len(data["items"])
            return _refresh_oss_urls(data)
    except (OSError, json.JSONDecodeError):
        pass
    return rebuild_manifest(namespace)


def lookup_item(
    namespace: str, book_id: str, key: str
) -> dict[str, Any] | None:
    bid = sanitize_segment(book_id, fallback="book")
    kid = sanitize_segment(key, fallback="item")
    for item in load_manifest(namespace).get("items", []):
        if item.get("book_id") == bid and item.get("key") == kid:
            return item
    return None


def save_upload(
    *,
    create_only: bool = False,
    namespace: str,
    book_id: str,
    key: str,
    filename: str,
    data: bytes,
) -> dict[str, Any]:
    if not data:
        raise ValueError("empty upload")
    ext = Path(filename or key or "").suffix.lower()
    if (
        ext not in _AUDIO_EXT
        and ext not in _VIDEO_EXT
        and not (namespace == "misc" and key.startswith("feedback_") and ext in {".png", ".jpg", ".jpeg", ".webp"})
        and ext not in _SUBTITLE_EXT
    ):
        raise ValueError(f"unsupported media type: {ext or '(none)'}")
    bid = sanitize_segment(book_id, fallback="book")
    # Nested keys (e.g. "01/en.srt") → oral_core_9000/01/en.srt
    raw_key = (key or Path(filename or "item").stem).replace("\\", "/").strip("/")
    parts = [sanitize_segment(p, fallback="item") for p in raw_key.split("/") if p]
    if not parts:
        parts = ["item"]
    # If last segment has no extension, append upload ext.
    last = parts[-1]
    if not Path(last).suffix:
        last = f"{last}{ext}"
        parts[-1] = last
    if create_only and bid.startswith("user_"):
        raise ValueError("个人目录不可用于教材上传")
    dest = namespace_root(namespace) / bid
    for segment in parts[:-1]:
        dest = dest / segment
    dest.mkdir(parents=True, exist_ok=True)
    dest = dest / parts[-1]
    rel = dest.relative_to(media_cache_root()).as_posix()
    if create_only:
        oss_storage.create_media(rel, data, dest)
    else:
        oss_storage.persist_bytes(rel, data, local_path=dest)
    # Audio/video rebuild book/key manifest; subtitle files are served via /media.
    if bid.startswith("user_") and ext in _AUDIO_EXT:
        item = {"book_id": bid, "key": Path(parts[-1]).stem, "video_url": None,
                "audio_url": public_url(namespace, "/".join([bid, *parts]))}
        manifest_count = None
    elif ext in _AUDIO_EXT or ext in _VIDEO_EXT:
        manifest = rebuild_manifest(namespace)
        item = next(
            (
                x
                for x in manifest["items"]
                if x["book_id"] == bid and x["key"] == Path(parts[-1]).stem
            ),
            None,
        )
        manifest_count = manifest["count"]
    else:
        item = None
        manifest_count = load_manifest(namespace).get("count", 0)
    return {
        "namespace": assert_namespace(namespace),
        "book_id": bid,
        "key": "/".join(parts),
        "path": str(dest.relative_to(media_cache_root())),
        "size": len(data),
        "item": item,
        "manifest_count": manifest_count,
    }
