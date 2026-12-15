import asyncio
import base64
import shutil
import struct
import subprocess
import threading
from pathlib import Path
from unittest.mock import AsyncMock, Mock

import pytest

from app import main, speech_envelope as envelope


URL = '/api/tts/cache/' + 'a' * 40 + '.mp3'


def clip(root, url=URL):
    path = root / 'tts' / 'cache' / Path(url).name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b'X' * 80)
    return path


def test_levels_are_linear_and_use_a_partial_last_frame():
    pcm = struct.pack('<321h', *([0] * 160 + [-16384, 16384] * 80 + [-32768]))
    assert base64.b64decode(envelope._rms(pcm), validate=True) == bytes([0, 128, 255])
    assert envelope._rms(b'') is None
    assert envelope._rms(b'x') is None
    assert envelope._rms(bytes(60 * 16000 + 2)) is None


@pytest.mark.asyncio
async def test_envelope_is_optional_and_does_not_resynthesize(tmp_path, monkeypatch):
    speak = AsyncMock(return_value=(URL, 'cache'))
    measure = AsyncMock(return_value='AAEC')
    monkeypatch.setattr(main.pipeline, 'synthesize_speech_with_provider', speak)
    monkeypatch.setattr(main, 'speech_envelope', measure)
    original = await main.speak_tts(main.SpeakBody(text='Yellow.'))
    measure.assert_not_awaited()
    assert 'rms_20ms' not in original
    enriched = await main.speak_tts(main.SpeakBody(text='Yellow.', include_envelope=True))
    assert enriched == {**original, 'rms_20ms': 'AAEC'}
    measure.assert_awaited_once_with(main.settings.data_dir, URL)
    measure.return_value = None
    assert await main.speak_tts(main.SpeakBody(text='Yellow.', include_envelope=True)) == original
    assert speak.await_count == 3


@pytest.mark.asyncio
async def test_checks_path_and_size_before_running_decoder(tmp_path, monkeypatch):
    decode = Mock()
    monkeypatch.setattr(envelope, '_decode', decode)
    for url in (URL, 'https://remote.test' + URL, URL + '?other', URL.replace('cache/', 'cache/../')):
        assert await envelope.speech_envelope(tmp_path, url) is None
    path = clip(tmp_path)
    path.write_bytes(b'x' * (4 * 1024 * 1024 + 1))
    assert await envelope.speech_envelope(tmp_path, URL) is None
    path.unlink()
    path.symlink_to(clip(tmp_path, URL.replace('a' * 40, 'b' * 40)))
    assert await envelope.speech_envelope(tmp_path, URL) is None
    decode.assert_not_called()


@pytest.mark.asyncio
async def test_decoder_failure_is_retryable_and_cache_tracks_file_identity(tmp_path, monkeypatch):
    path = clip(tmp_path)
    success = bytes(320)
    run = Mock(side_effect=[FileNotFoundError(), ImportError(), success, success])
    monkeypatch.setattr(envelope, '_read_pcm', run)
    assert await envelope.speech_envelope(tmp_path, URL) is None
    assert await envelope.speech_envelope(tmp_path, URL) is None
    assert await envelope.speech_envelope(tmp_path, URL) == 'AA=='
    assert await envelope.speech_envelope(tmp_path, URL) == 'AA=='
    assert run.call_count == 3
    path.write_bytes(b'Y' * 100)
    assert await envelope.speech_envelope(tmp_path, URL) == 'AA=='
    assert run.call_count == 4


@pytest.mark.asyncio
async def test_slow_jobs_are_bounded_and_shared_even_after_timeout(tmp_path, monkeypatch):
    clip(tmp_path)
    done = threading.Event()
    decode = Mock(side_effect=lambda *args: done.wait(2) and 'AA==')
    monkeypatch.setattr(envelope, '_decode', decode)
    monkeypatch.setattr(envelope, '_MAX_JOBS', 1)
    monkeypatch.setattr(envelope, '_WAIT_SECONDS', .02)
    other = URL.replace('a' * 40, 'b' * 40)
    clip(tmp_path, other)
    try:
        assert await asyncio.gather(*(envelope.speech_envelope(tmp_path, URL) for _ in range(4))) == [None] * 4
        assert await envelope.speech_envelope(tmp_path, other) is None
        assert len(envelope._pending) == 1
    finally:
        done.set()
        await asyncio.gather(*envelope._pending.values())
    assert not envelope._pending
    decode.assert_called_once()


@pytest.mark.asyncio
@pytest.mark.skipif(not shutil.which('ffmpeg'), reason='local decoder unavailable')
async def test_measures_real_mp3_with_silence_and_tone(tmp_path):
    pytest.importorskip('miniaudio')
    path = clip(tmp_path)
    subprocess.run([
        'ffmpeg', '-nostdin', '-v', 'error', '-f', 'lavfi', '-i',
        'sine=frequency=500:sample_rate=24000:duration=0.2',
        '-af', 'adelay=200:all=1', '-y', str(path),
    ], check=True, timeout=5)
    result = await envelope.speech_envelope(tmp_path, URL)
    levels = base64.b64decode(result, validate=True)
    assert len(levels) == 20
    assert not any(levels[:8])
    assert all(10 < value < 40 for value in levels[11:])
