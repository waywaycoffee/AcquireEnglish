"""Optional 20 ms lip-sync measurements from a finished local coach recording."""
from __future__ import annotations

import asyncio
import base64
import math
import re
import stat
import struct
from contextlib import closing
from functools import lru_cache
from pathlib import Path

_CACHE_URL = re.compile(r'/api/tts/cache/([0-9a-f]{40}\.mp3)')
_SAMPLE_RATE = 8000
_FRAME_BYTES = 2 * (_SAMPLE_RATE // 50)
_MAX_PCM = 60 * _SAMPLE_RATE * 2
_MAX_JOBS = 2
_WAIT_SECONDS = 0.12
_pending: dict[Path, asyncio.Task[str | None]] = {}


def _rms(pcm: bytes) -> str | None:
    if not pcm or len(pcm) > _MAX_PCM or len(pcm) % 2:
        return None
    levels = bytearray()
    for offset in range(0, len(pcm), _FRAME_BYTES):
        block = pcm[offset:offset + _FRAME_BYTES]
        samples = struct.unpack(f'<{len(block) // 2}h', block)
        rms = math.sqrt(sum(x * x for x in samples) / len(samples)) / 32768
        levels.append(round(255 * rms))
    return base64.b64encode(levels).decode('ascii')


def _read_pcm(path: Path) -> bytes:
    # The optional animation track must never delay or disable voice playback.
    # Decode incrementally in-process instead of launching ffmpeg per line.
    import miniaudio

    pcm = bytearray()
    try:
        with closing(miniaudio.stream_file(
            str(path), output_format=miniaudio.SampleFormat.SIGNED16,
            nchannels=1, sample_rate=_SAMPLE_RATE, frames_to_read=2048,
        )) as stream:
            for block in stream:
                pcm.extend(block.tobytes())
                if len(pcm) > _MAX_PCM:
                    return b''
    except miniaudio.MiniaudioError as error:
        raise ValueError('Invalid audio') from error
    return bytes(pcm)


@lru_cache(maxsize=128)
def _decode(path: Path, inode: int, mtime_ns: int, size: int) -> str | None:
    # Include file identity in the key in case the recording was regenerated.
    return _rms(_read_pcm(path))


async def _measure(path: Path) -> str | None:
    try:
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or not 64 < info.st_size <= 4 * 1024 * 1024:
            return None
        return await asyncio.to_thread(_decode, path, info.st_ino, info.st_mtime_ns, info.st_size)
    except (OSError, ImportError, RuntimeError, ValueError):
        return None
    finally:
        _pending.pop(path, None)


async def speech_envelope(data_dir: Path, tts_url: str) -> str | None:
    match = _CACHE_URL.fullmatch(tts_url)
    if not match:
        return None
    path = data_dir / 'tts' / 'cache' / match[1]
    # One event loop per worker. Never queue optional work behind other clips.
    task = _pending.get(path)
    if task is None:
        if len(_pending) >= _MAX_JOBS:
            return None
        task = asyncio.create_task(_measure(path))
        _pending[path] = task
    try:
        # Keep the slot occupied until the decoder has actually finished.
        return await asyncio.wait_for(asyncio.shield(task), _WAIT_SECONDS)
    except asyncio.TimeoutError:
        return None
