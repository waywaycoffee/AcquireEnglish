"""DeepTutor audio-overview follow-up: DashScope TTS → OSS (misc namespace)."""

from __future__ import annotations

import hashlib
import logging
import re
from pathlib import Path

log = logging.getLogger(__name__)

_OVERVIEW_TTS_MAX = 1800


def _tts_text_from_overview(parsed: dict) -> str:
    outline = str(parsed.get("outline") or "").strip()
    if len(outline) >= 12:
        return outline[:_OVERVIEW_TTS_MAX]
    parts: list[str] = []
    for row in parsed.get("sections") or []:
        if not isinstance(row, dict):
            continue
        title = str(row.get("title") or "").strip()
        summary = str(row.get("summary") or "").strip()
        if title and summary:
            parts.append(f"{title}. {summary}")
        elif summary:
            parts.append(summary)
        elif title:
            parts.append(title)
    joined = " ".join(parts).strip()
    return (joined or outline)[:_OVERVIEW_TTS_MAX]


async def attach_overview_audio(
    *,
    user_id: int,
    material_id: str,
    parsed: dict,
) -> dict:
    """Best-effort TTS upload; never fails the HTTP route."""
    parsed = dict(parsed or {})
    text = _tts_text_from_overview(parsed)
    if len(text) < 8:
        parsed["audio_url"] = ""
        parsed["tts_error"] = "no_text"
        return parsed

    from app.config import settings

    if not (settings.dashscope_api_key or "").strip():
        parsed["audio_url"] = ""
        parsed["tts_error"] = "no_dashscope"
        return parsed

    try:
        from app.services.oss_storage import oss_configured, put_file, public_url_for_relative
        from app.services.reading_aliyun import QwenAudioTts
    except Exception as exc:  # noqa: BLE001
        log.debug("overview tts import skip: %s", exc)
        parsed["audio_url"] = ""
        parsed["tts_error"] = "deps"
        return parsed

    safe_mid = re.sub(r"[^a-zA-Z0-9_.-]+", "_", (material_id or "general"))[:48]
    digest = hashlib.sha256(text.encode("utf-8")).hexdigest()[:16]
    rel = f"misc/tutor_overview/u{int(user_id)}/{safe_mid}_{digest}.mp3"
    cache_root = Path(settings.media_cache_dir).expanduser() / "misc" / "tutor_overview"
    cache_root.mkdir(parents=True, exist_ok=True)
    local = cache_root / f"{safe_mid}_{digest}.mp3"

    try:
        tts = QwenAudioTts(settings.dashscope_api_key)
        await tts.synthesize(text[:_OVERVIEW_TTS_MAX], str(local))
        if not local.is_file() or local.stat().st_size < 64:
            parsed["audio_url"] = ""
            parsed["tts_error"] = "empty_audio"
            return parsed
        url = ""
        if oss_configured():
            put_file(rel, local, content_type="audio/mpeg")
            url = public_url_for_relative(rel) or ""
        if not url:
            base = (settings.media_public_base or "").rstrip("/")
            url = f"{base}/media/{rel}" if base else ""
        parsed["audio_url"] = url
        parsed["audio_ready"] = bool(url)
        parsed.pop("audio_todo", None)
        parsed.pop("audio_note", None)
        if not url:
            parsed["tts_error"] = "no_public_url"
    except Exception as exc:  # noqa: BLE001
        log.info("overview tts skip uid=%s: %s", user_id, exc)
        parsed["audio_url"] = ""
        parsed["tts_error"] = "synth_failed"
    return parsed