"""Content-addressed reading TTS under media_cache_dir/reading/tts/."""

from __future__ import annotations

import hashlib
import re
from pathlib import Path

from app.services import content_media as cm

_VOICE_SAFE = re.compile(r"[^a-zA-Z0-9_\-]+")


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


def lookup_url(*, text: str, voice: str = "", language: str = "en") -> dict | None:
    spoken = normalize_speech_text(text)
    if not spoken:
        return None
    digest = speech_hash(spoken, voice=voice, language=language)
    path = cache_file_path(voice=voice, digest=digest)
    rel = cache_relative_path(voice=voice, digest=digest)
    local_size = path.stat().st_size if path.is_file() else 0
    if local_size < 64:
        from app.services import oss_storage

        if not oss_storage.object_exists(f"reading/{rel}"):
            return None
    return {
        "hash": digest,
        "voice": voice_segment(voice),
        "language": (language or "en").strip().lower() or "en",
        "audio_url": cm.public_url("reading", rel),
        "relative": rel,
        "bytes": local_size,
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

    stored = oss_storage.persist_bytes(f"reading/{rel}", data, local_path=path)
    # TTS is content-addressed and can be looked up in OSS with HEAD. Once the
    # upload succeeded, do not consume ECS disk with a duplicate audio blob.
    if stored.get("oss_key") and path.is_file():
        path.unlink(missing_ok=True)
    return {
        "hash": digest,
        "voice": voice_segment(voice),
        "language": (language or "en").strip().lower() or "en",
        "audio_url": cm.public_url("reading", rel),
        "relative": rel,
        "bytes": len(data),
        "stored": True,
    }
