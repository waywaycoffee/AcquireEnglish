"""Tutor Q&A reply: DashScope TTS → OSS (misc namespace), mirrors audio-overview."""

from __future__ import annotations

import hashlib
import logging
import re
from pathlib import Path

from app.services import tutor_persona

log = logging.getLogger(__name__)

_REPLY_TTS_MAX = 1200


async def attach_reply_audio(
    *,
    user_id: int,
    session_id: str,
    material_id: str,
    reply_text: str,
) -> dict[str, str]:
    """Best-effort TTS; returns {audio_url, tts_error?}. Never raises."""
    out: dict[str, str] = {"audio_url": ""}
    text = tutor_persona.text_for_tts(reply_text)
    if len(text) < 4:
        out["tts_error"] = "no_text"
        return out

    from app.config import settings

    if not (settings.dashscope_api_key or "").strip():
        out["tts_error"] = "no_dashscope"
        return out

    try:
        from app.services.oss_storage import oss_configured, put_file, public_url_for_relative
        from app.services.reading_aliyun import QwenAudioTts
    except Exception as exc:  # noqa: BLE001
        log.debug("tutor reply tts import skip: %s", exc)
        out["tts_error"] = "deps"
        return out

    safe_sid = re.sub(r"[^a-zA-Z0-9_.-]+", "_", (session_id or "sess"))[:24]
    safe_mid = re.sub(r"[^a-zA-Z0-9_.-]+", "_", (material_id or "general"))[:32]
    digest = hashlib.sha256(text.encode("utf-8")).hexdigest()[:16]
    rel = f"misc/tutor_reply/u{int(user_id)}/{safe_sid}_{safe_mid}_{digest}.mp3"
    cache_root = Path(settings.media_cache_dir).expanduser() / "misc" / "tutor_reply"
    cache_root.mkdir(parents=True, exist_ok=True)
    local = cache_root / f"{safe_sid}_{digest}.mp3"

    try:
        tts = QwenAudioTts(settings.dashscope_api_key)
        await tts.synthesize(text[:_REPLY_TTS_MAX], str(local))
        if not local.is_file() or local.stat().st_size < 64:
            out["tts_error"] = "empty_audio"
            return out
        url = ""
        if oss_configured():
            put_file(rel, local, content_type="audio/mpeg")
            url = public_url_for_relative(rel) or ""
        if not url:
            base = (settings.media_public_base or "").rstrip("/")
            url = f"{base}/media/{rel}" if base else ""
        out["audio_url"] = url
        if not url:
            out["tts_error"] = "no_public_url"
    except Exception as exc:  # noqa: BLE001
        log.info("tutor reply tts skip uid=%s: %s", user_id, exc)
        out["tts_error"] = "synth_failed"
    return out