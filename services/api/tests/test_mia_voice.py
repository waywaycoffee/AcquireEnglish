import asyncio
import io
from unittest.mock import AsyncMock

import pytest
from fastapi import HTTPException, UploadFile
from app.routers import learn_loop, reading_speech
from app.services import tutor_asr, compute_routing


@pytest.mark.parametrize("name", ["answer.m4a", "tutor.m4a", "photo-express.m4a"])
def test_legacy_scope(name, monkeypatch):
    reading = AsyncMock(return_value="puppy")
    normal = AsyncMock(return_value="other")
    monkeypatch.setattr(tutor_asr, "transcribe_reading_answer", reading)
    monkeypatch.setattr(tutor_asr, "transcribe_tutor_audio", normal)
    upload = UploadFile(io.BytesIO(b"data"), filename=name)
    result = asyncio.run(learn_loop.tutor_asr(upload, None))
    assert result["text"] == ("puppy" if name == "answer.m4a" else "other")
    assert reading.await_count + normal.await_count == 1


def test_silence_and_clicks():
    assert not tutor_asr._has_speech_level(bytes(64000))
    assert not tutor_asr._has_speech_level(b"\xff\x1f"*320 + bytes(32000))
    assert tutor_asr._has_speech_level(b"\x00\x01"*960)


def test_off(monkeypatch):
    monkeypatch.setattr(compute_routing, "online_asr_provider", lambda: "off")
    with pytest.raises(ValueError):
        asyncio.run(tutor_asr.transcribe_reading_answer(bytes(2048)))


def test_no_cloud_synth_on_local_cache_miss(monkeypatch):
    monkeypatch.setattr(compute_routing, "online_tts_provider", lambda: "local_gpu")
    monkeypatch.setattr(reading_speech, "_configured", lambda: True)
    monkeypatch.setattr(reading_speech.rsc, "lookup_url", lambda **kw: None)
    body = reading_speech.Speech(text="A small puppy.")
    assert asyncio.run(reading_speech.speech(body, None, None))["provider"] == "device"
    monkeypatch.setattr(reading_speech.rsc, "lookup_url", lambda **kw: dict(audio_url="cached", hash="a"))
    assert asyncio.run(reading_speech.speech(body, None, None))["audio_url"] == "cached"
