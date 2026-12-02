"""Content-addressed reading TTS under media_cache_dir/reading/tts/."""

from __future__ import annotations

import hashlib
import logging
import re
from pathlib import Path

from app.config import settings
from app.services import content_media as cm

_VOICE_SAFE = re.compile(r"[^a-zA-Z0-9_\-]+")
logger = logging.getLogger(__name__)


def normalize_speech_text(text: str) -> str:
    return " ".join((text or "").strip().split())


def speech_hash(
    text: str,
    *,
    voice: str = "",
    language: str = "en",
) -> str:
    payload = "|".join(
        [
            normalize_speech_text(text),
            (voice or "").strip().lower(),
            (language or "en").strip().lower() or "en",
        ]
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:40]


def voice_segment(voice: str) -> str:
    cleaned = _VOICE_SAFE.sub("-", (voice or "default").strip().lower()).strip("-")
    return cleaned or "default"


def cache_relative_path(*, voice: str, digest: str) -> str:
    return f"tts/{voice_segment(voice)}/{digest}.mp3"


def cache_file_path(*, voice: str, digest: str) -> Path:
    return cm.namespace_root("reading") / cache_relative_path(voice=voice, digest=digest)


def _local_ready(path: Path) -> bool:
    try:
        return path.is_file() and path.stat().st_size >= 64
    except OSError:
        return False


def _nginx_media_url(rel: str) -> str:
    """Playback via ECS nginx /media/ — supports HEAD (unlike GET-signed OSS URLs)."""
    base = (settings.media_public_base or "").rstrip("/")
    if base:
        return f"{base}/media/reading/{rel}"
    return f"/media/reading/{rel}"


def _playback_url(*, rel: str, path: Path) -> str:
    # media_kit / libmpv often HEADs first. Aliyun V4 signed URLs are method-
    # scoped to GET, so HEAD returns 403 and playback never starts. Prefer the
    # local nginx alias whenever the blob is on disk.
    if _local_ready(path):
        return _nginx_media_url(rel)
    return cm.public_url("reading", rel)


def _ensure_local(*, voice: str, digest: str) -> Path | None:
    """Return a local TTS path, hydrating from OSS when needed."""
    path = cache_file_path(voice=voice, digest=digest)
    if _local_ready(path):
        return path
    rel = cache_relative_path(voice=voice, digest=digest)
    from app.services import oss_storage

    oss_rel = f"reading/{rel}"
    if not oss_storage.object_exists(oss_rel):
        return None
    try:
        data = oss_storage.get_bytes(oss_rel)
    except Exception:  # noqa: BLE001
        logger.exception("Failed to hydrate reading TTS from OSS: %s", oss_rel)
        return None
    if not data or len(data) < 64:
        return None
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def lookup_url(*, text: str, voice: str = "", language: str = "en") -> dict | None:
    spoken = normalize_speech_text(text)
    if not spoken:
        return None
    digest = speech_hash(spoken, voice=voice, language=language)
    path = _ensure_local(voice=voice, digest=digest)
    if path is None:
        return None
    rel = cache_relative_path(voice=voice, digest=digest)
    return {
        "hash": digest,
        "voice": voice_segment(voice),
        "language": (language or "en").strip().lower() or "en",
        "audio_url": _playback_url(rel=rel, path=path),
        "relative": rel,
        "bytes": path.stat().st_size,
    }


def save_bytes(
    data: bytes,
    *,
    text: str,
    voice: str = "",
    language: str = "en",
) -> dict:
    spoken = normalize_speech_text(text)
    if not spoken:
        raise ValueError("empty speech text")
    if not data:
        raise ValueError("empty audio payload")
    digest = speech_hash(spoken, voice=voice, language=language)
    path = cache_file_path(voice=voice, digest=digest)
    # TTS is content-addressed under reading/tts/ and looked up by hash —
    # do not rebuild the book media manifest (expensive rglob) on every synth.
    rel = cache_relative_path(voice=voice, digest=digest)
    from app.services import oss_storage

    stored = oss_storage.persist_bytes(
        f"reading/{rel}",
        data,
        local_path=path,
        content_type="audio/mpeg",
    )
    # Keep a local copy when configured so nginx /media/ can serve HEAD+GET.
    # Private OSS GET-signed URLs alone break media_kit (HEAD → 403).
    if (
        stored.get("oss_key")
        and path.is_file()
        and not settings.oss_keep_local_cache
    ):
        path.unlink(missing_ok=True)
    elif not _local_ready(path) and data:
        # persist_bytes may skip local when keep_local_cache is false; still
        # ensure we can return a playable nginx URL on this host.
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    return {
        "hash": digest,
        "voice": voice_segment(voice),
        "language": (language or "en").strip().lower() or "en",
        "audio_url": _playback_url(rel=rel, path=path),
        "relative": rel,
        "bytes": len(data),
        "stored": True,
    }
