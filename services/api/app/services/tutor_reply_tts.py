"""Tutor Q&A reply: DashScope TTS → inline base64 + async OSS (misc namespace)."""

from __future__ import annotations

import asyncio
import base64
import hashlib
import logging
import re
import time
from pathlib import Path

from app.services import tutor_persona

log = logging.getLogger(__name__)

_REPLY_TTS_MAX = 1200


def _schedule_oss_upload(rel: str, local: Path) -> None:
    """Upload after HTTP returns so TTS bytes can ship in the same response."""

    async def _run() -> None:
        try:
            from app.services.oss_storage import oss_configured, put_file

            if not oss_configured():
                return
            await asyncio.to_thread(
                put_file, rel, local, content_type="audio/mpeg"
            )
        except Exception as exc:  # noqa: BLE001
            log.debug("tutor reply oss bg uid: %s", exc)

    try:
        loop = asyncio.get_running_loop()
        loop.create_task(_run())
    except RuntimeError:
        pass


async def attach_reply_audio(
    *,
    user_id: int,
    session_id: str,
    material_id: str,
    reply_text: str,
    fast: bool = True,
    voice_style: str | None = None,
) -> dict[str, str | int | dict[str, int]]:
    """Best-effort TTS; returns audio_url, audio_base64, timings. Never raises."""
    out: dict[str, str | int | dict[str, int]] = {"audio_url": "", "audio_base64": ""}
    timings: dict[str, int] = {}
    t_total = time.perf_counter()

    text = tutor_persona.text_for_tts(reply_text)
    if len(text) < 4:
        out["tts_error"] = "no_text"
        timings["tts_ms"] = 0
        timings["oss_ms"] = 0
        timings["total_ms"] = 0
        out["timings"] = timings
        return out

    tts_text = (
        tutor_persona.first_spoken_chunk(text) if fast else text[:_REPLY_TTS_MAX]
    )

    from app.config import settings

    from app.services.compute_routing import online_tts_allowed, online_tts_provider

    tts_lane = online_tts_provider()
    if not online_tts_allowed() or tts_lane == "local_gpu":
        out["tts_error"] = (
            "tts_off" if tts_lane == "off" else "tts_local_gpu_only"
        )
        timings["total_ms"] = int((time.perf_counter() - t_total) * 1000)
        out["timings"] = timings
        return out

    if not (settings.dashscope_api_key or "").strip():
        out["tts_error"] = "no_dashscope"
        timings["total_ms"] = int((time.perf_counter() - t_total) * 1000)
        out["timings"] = timings
        return out

    try:
        from app.services.oss_storage import oss_configured, public_url_for_relative
        from app.services.reading_aliyun import QwenAudioTts
    except Exception as exc:  # noqa: BLE001
        log.debug("tutor reply tts import skip: %s", exc)
        out["tts_error"] = "deps"
        timings["total_ms"] = int((time.perf_counter() - t_total) * 1000)
        out["timings"] = timings
        return out

    safe_sid = re.sub(r"[^a-zA-Z0-9_.-]+", "_", (session_id or "sess"))[:24]
    safe_mid = re.sub(r"[^a-zA-Z0-9_.-]+", "_", (material_id or "general"))[:32]
    digest = hashlib.sha256(tts_text.encode("utf-8")).hexdigest()[:16]
    rel = f"misc/tutor_reply/u{int(user_id)}/{safe_sid}_{safe_mid}_{digest}.mp3"
    cache_root = Path(settings.media_cache_dir).expanduser() / "misc" / "tutor_reply"
    cache_root.mkdir(parents=True, exist_ok=True)
    local = cache_root / f"{safe_sid}_{digest}.mp3"

    try:
        t_tts = time.perf_counter()
        speaker = tutor_persona.tts_voice_for_style(voice_style, settings=settings)
        tts = QwenAudioTts(settings.dashscope_api_key)
        await tts.synthesize(tts_text, str(local), voice=speaker)
        timings["tts_ms"] = int((time.perf_counter() - t_tts) * 1000)

        if not local.is_file() or local.stat().st_size < 64:
            out["tts_error"] = "empty_audio"
            timings["oss_ms"] = 0
            timings["total_ms"] = int((time.perf_counter() - t_total) * 1000)
            out["timings"] = timings
            return out

        raw_audio = local.read_bytes()
        out["audio_base64"] = base64.b64encode(raw_audio).decode("ascii")

        url = ""
        if oss_configured():
            _schedule_oss_upload(rel, local)
            url = public_url_for_relative(rel) or ""
        if not url:
            base = (settings.media_public_base or "").rstrip("/")
            url = f"{base}/media/{rel}" if base else ""
        out["audio_url"] = url
        timings["oss_ms"] = 0
        if not url:
            out["tts_error"] = "no_public_url"
    except Exception as exc:  # noqa: BLE001
        log.info("tutor reply tts skip uid=%s: %s", user_id, exc)
        out["tts_error"] = "synth_failed"
        timings.setdefault("tts_ms", 0)
        timings["oss_ms"] = 0

    timings["total_ms"] = int((time.perf_counter() - t_total) * 1000)
    out["timings"] = timings
    return out