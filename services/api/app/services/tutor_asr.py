"""Tutor voice input: upload audio → DashScope ASR plain text (ECS keys only)."""

from __future__ import annotations

import logging
import tempfile
from pathlib import Path

log = logging.getLogger(__name__)


async def transcribe_tutor_audio(
    audio_bytes: bytes,
    *,
    filename: str = "tutor.m4a",
    language: str = "zh",
) -> str:
    from app.config import settings

    key = (settings.dashscope_api_key or "").strip()
    if not key:
        raise ValueError("语音识别暂未开通")
    if not audio_bytes or len(audio_bytes) < 128:
        raise ValueError("录音太短，请再说一次")

    from app.asr_dashscope import transcribe_file_to_srt

    suffix = Path(filename).suffix or ".m4a"
    with tempfile.NamedTemporaryFile(suffix=suffix, delete=False) as tmp:
        tmp.write(audio_bytes)
        path = Path(tmp.name)

    try:
        # Reuse file-transcribe pipeline; take plain text from cues.
        srt = await transcribe_file_to_srt(
            path,
            api_key=key,
            language=language,
        )
        lines = [ln.strip() for ln in srt.splitlines() if ln.strip() and "-->" not in ln]
        text = " ".join(
            ln for ln in lines if not ln.isdigit()
        ).strip()
        if text:
            return text[:2000]
        raise ValueError("没听清，请靠近麦克风再说一遍")
    except ValueError:
        raise
    except Exception as exc:
        log.info("tutor asr failed: %s", exc)
        raise ValueError("语音识别失败，请稍后重试") from exc
    finally:
        try:
            path.unlink(missing_ok=True)
        except OSError:
            pass