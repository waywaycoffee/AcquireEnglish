"""Tutor voice input: upload audio → DashScope ASR plain text (ECS keys only)."""

from __future__ import annotations

import logging
import struct
import tempfile
from pathlib import Path

from app.services import reading_usage

log = logging.getLogger(__name__)


async def transcribe_tutor_audio(
    audio_bytes: bytes,
    *,
    filename: str = "tutor.m4a",
    language: str = "zh",
) -> str:
    from app.config import settings
    from app.services.compute_routing import (
        cloud_asr_online_allowed,
        online_asr_provider,
    )

    provider = online_asr_provider()
    if provider == "off":
        raise ValueError("语音识别已关闭（算力链路）")
    if provider == "local_gpu":
        raise ValueError(
            "在线 ASR 已切到本机 Whisper；请启动 GPU worker，或后台改回百炼"
        )
    if not cloud_asr_online_allowed():
        raise ValueError("语音识别暂未开通")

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


# PCM, mono, 16 kHz, 32 kB/s, two-byte frames, 16 bits per sample.
_READING_FMT = struct.pack("<HHIIHH", 1, 1, 16000, 32000, 2, 16)
_MAX_PCM_BYTES = 60 * 32000


def _reading_wav_pcm(raw: bytes) -> bytes:
    """Check the complete RIFF container, including padding and any trailing chunks."""
    invalid = "WAV 录音格式错误或不完整"
    if (len(raw) < 44 or raw[:4] != b"RIFF" or raw[8:12] != b"WAVE"
            or struct.unpack_from("<I", raw, 4)[0] != len(raw) - 8):
        raise ValueError(invalid)
    pos = 12
    chunks = 0
    seen_fmt = False
    pcm = None
    while pos < len(raw):
        chunks += 1
        if chunks > 64 or len(raw) - pos < 8:
            raise ValueError(invalid)
        tag, size = struct.unpack_from("<4sI", raw, pos)
        start = pos + 8
        end = start + size
        pos = end + (size & 1)
        if pos > len(raw):
            raise ValueError(invalid)
        if tag == b"fmt ":
            if seen_fmt or size not in (16, 18) or raw[start:end] not in (
                _READING_FMT, _READING_FMT + b"\x00\x00"
            ):
                raise ValueError("请使用 16 kHz 单声道 16 位 PCM WAV 录音")
            seen_fmt = True
        elif tag == b"data":
            if not seen_fmt or pcm is not None or size % 2:
                raise ValueError(invalid)
            if size > _MAX_PCM_BYTES:
                raise ValueError("请把回答控制在一分钟内")
            pcm = raw[start:end]
    if pcm is None:
        raise ValueError(invalid)
    return pcm


def _reading_wav(pcm: bytes) -> bytes:
    # Only send the validated samples. Ancillary chunks can contain private metadata.
    return struct.pack(
        "<4sI4s4sI16s4sI", b"RIFF", 36 + len(pcm), b"WAVE", b"fmt ", 16,
        _READING_FMT, b"data", len(pcm),
    ) + pcm


async def _reading_m4a_pcm(raw: bytes) -> bytes:
    """Decode legacy M4A through a short-lived, seekable input."""
    import asyncio

    if len(raw) < 256 or raw[4:8] != b"ftyp":
        raise ValueError("请使用 M4A 或 WAV 录音")
    with tempfile.TemporaryFile() as audio:
        audio.write(raw)
        audio.seek(0)
        proc = await asyncio.create_subprocess_exec(
            "ffmpeg", "-nostdin", "-loglevel", "error", "-protocol_whitelist", "file",
            "-f", "mov", "-i", "/dev/stdin", "-vn", "-t", "61", "-ac", "1", "-ar", "16000",
            "-f", "s16le", "pipe:1", stdin=audio,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
        )
        try:
            pcm, _ = await asyncio.wait_for(proc.communicate(), 6)
        finally:
            if proc.returncode is None:
                proc.kill()
                await proc.wait()
    if proc.returncode:
        raise ValueError("录音太短或无法读取")
    return pcm


async def transcribe_reading_answer(raw: bytes) -> str:
    """Short bilingual read-along turns, with a decoder-free PCM WAV path."""
    import base64
    import httpx
    from app.config import settings
    from app.services.compute_routing import online_asr_provider

    if online_asr_provider() == "off":
        raise ValueError("语音识别已关闭")
    key = (settings.dashscope_api_key or "").strip()
    if not key:
        raise RuntimeError("ASR unavailable")
    is_wav = raw.startswith(b"RIFF")
    pcm = _reading_wav_pcm(raw) if is_wav else await _reading_m4a_pcm(raw)
    if len(pcm) < 6400:
        raise ValueError("录音太短或无法读取")
    if len(pcm) > _MAX_PCM_BYTES:
        raise ValueError("请把回答控制在一分钟内")
    # Silence sometimes produces a plausible filler phrase. Check locally first.
    if not _has_speech_level(pcm):
        return ""
    mime = "audio/wav" if is_wav else "audio/m4a"
    data = base64.b64encode(_reading_wav(pcm) if is_wav else raw).decode("ascii")
    async with httpx.AsyncClient(timeout=12) as client:
        response = await client.post(
            "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
            headers={"Authorization": f"Bearer {key}"},
            json={"model": "qwen3-asr-flash", "messages": [{
                "role": "user", "content": [{"type": "input_audio", "input_audio": {
                    "data": f"data:{mime};base64," + data,
                }}],
            }]},
        )
        response.raise_for_status()
        result = response.json()
        if not isinstance(result, dict):
            raise TypeError("Invalid reading ASR response")
        async with reading_usage.collect(""):
            reading_usage.observe(
                "dashscope", result.get("model") or "qwen3-asr-flash",
                result.get("usage"), result.get("id") or result.get("request_id"),
                kind="asr", unit="seconds", estimate=len(pcm) / 32000,
            )
        text = result["choices"][0]["message"]["content"]
    return (text or "").strip()[:2000]


def _has_speech_level(pcm: bytes) -> bool:
    """Require at least 60 ms of signal above approximately -51 dBFS."""
    samples = memoryview(pcm).cast("h")
    active = 0
    for pos in range(0, len(samples) - 319, 320):
        if sum(x*x for x in samples[pos:pos+320]) > 320 * 90**2:
            active += 1
            if active >= 3:
                return True
    return False
