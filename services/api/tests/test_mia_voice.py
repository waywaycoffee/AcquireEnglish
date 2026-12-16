import asyncio
import base64
import io
import struct
import wave
from unittest.mock import AsyncMock, Mock

import httpx
import pytest
from fastapi import HTTPException, UploadFile
from app.config import settings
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


def _wav(pcm=b"\x00\x01" * 3200):
    stream = io.BytesIO()
    with wave.open(stream, "wb") as writer:
        writer.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        writer.writeframes(pcm)
    return stream.getvalue()


def _riff(chunks):
    return b"RIFF" + struct.pack("<I", len(chunks) + 4) + b"WAVE" + chunks


@pytest.fixture
def asr_post(monkeypatch):
    monkeypatch.setattr(compute_routing, "online_asr_provider", lambda: "dashscope")
    monkeypatch.setattr(settings, "dashscope_api_key", "test")
    monkeypatch.setattr(
        asyncio, "create_subprocess_exec", AsyncMock(side_effect=AssertionError("unexpected ffmpeg"))
    )
    post = AsyncMock(return_value=httpx.Response(
        200, request=httpx.Request("POST", "https://example.test/"),
        json={"choices": [{"message": {"content": " A puppy! "}}]},
    ))
    monkeypatch.setattr(httpx.AsyncClient, "post", post)
    return post


def _posted_audio(post):
    post.assert_awaited_once()
    message = post.await_args.kwargs["json"]["messages"][0]
    data = message["content"][0]["input_audio"]["data"]
    mime, encoded = data.split(",", 1)
    return mime, base64.b64decode(encoded, validate=True)


def test_reading_wav_strips_metadata_without_ffmpeg(asr_post):
    canonical = _wav()
    junk = b"JUNK" + struct.pack("<I", 7) + b"private\0"
    raw = _riff(junk + canonical[12:36] + junk + canonical[36:] + junk)
    assert asyncio.run(tutor_asr.transcribe_reading_answer(raw)) == "A puppy!"
    assert _posted_audio(asr_post) == ("data:audio/wav;base64", canonical)
    asyncio.create_subprocess_exec.assert_not_awaited()


@pytest.mark.parametrize("offset,value", [
    (8, b"AVI "), (20, b"\x03"), (22, b"\x02"), (24, struct.pack("<I", 44100)),
    (28, struct.pack("<I", 64000)), (32, b"\x04"), (34, b"\x08"),
    (40, struct.pack("<I", 0xffffffff)),
])
def test_reading_wav_rejects_bad_header(asr_post, offset, value):
    raw = bytearray(_wav())
    raw[offset:offset + len(value)] = value
    with pytest.raises(ValueError):
        asyncio.run(tutor_asr.transcribe_reading_answer(bytes(raw)))
    asr_post.assert_not_awaited()


def test_reading_wav_rejects_invalid_lengths_and_chunks(asr_post):
    raw = _wav()
    fmt, data = raw[12:36], raw[36:]
    for bad in (
        raw[:-2], _riff(raw[12:-2]), _riff(raw[12:] + b"JUNK"),
        _riff(fmt + fmt + data), _riff(fmt + data + data), _riff(data + fmt),
        _riff(fmt + data + b"JUNK\0\0\0\0" * 63),
        _riff(fmt + b"data" + struct.pack("<I", 6399) + data[8:]),
        _wav(bytes(6398)), _wav(bytes(60 * 32000 + 2)),
    ):
        with pytest.raises(ValueError):
            asyncio.run(tutor_asr.transcribe_reading_answer(bad))
    asr_post.assert_not_awaited()


def test_reading_wav_silence_and_clicks_skip_cloud(asr_post):
    for pcm in (bytes(6400), b"\xff\x1f" * 320 + bytes(6400), bytes(60 * 32000)):
        assert asyncio.run(tutor_asr.transcribe_reading_answer(_wav(pcm))) == ""
    asr_post.assert_not_awaited()


def test_reading_m4a_preserves_original_payload(asr_post, monkeypatch):
    raw = b"\0\0\0\x18ftypM4A " + bytes(256)
    proc = Mock(returncode=0, communicate=AsyncMock(return_value=(b"\x00\x01" * 3200, None)))
    spawn = AsyncMock(return_value=proc)
    monkeypatch.setattr(asyncio, "create_subprocess_exec", spawn)
    assert asyncio.run(tutor_asr.transcribe_reading_answer(raw)) == "A puppy!"
    spawn.assert_awaited_once()
    assert spawn.await_args.args[0] == "ffmpeg"
    assert _posted_audio(asr_post) == ("data:audio/m4a;base64", raw)


def test_no_cloud_synth_on_local_cache_miss(monkeypatch):
    monkeypatch.setattr(compute_routing, "online_tts_provider", lambda: "local_gpu")
    monkeypatch.setattr(reading_speech, "_configured", lambda: True)
    monkeypatch.setattr(reading_speech.rsc, "lookup_url", lambda **kw: None)
    body = reading_speech.Speech(text="A small puppy.")
    assert asyncio.run(reading_speech.speech(body, None, None))["provider"] == "device"
    monkeypatch.setattr(reading_speech.rsc, "lookup_url", lambda **kw: dict(audio_url="cached", hash="a"))
    assert asyncio.run(reading_speech.speech(body, None, None))["audio_url"] == "cached"


@pytest.mark.parametrize("duration", [None, 1.5])
def test_reading_asr_usage_excludes_silence_and_marks_pcm_estimate(asr_post, monkeypatch, duration):
    write = AsyncMock()
    monkeypatch.setattr(tutor_asr.reading_usage, "record_usage_async", write)
    usage = {"prompt_tokens": 42, "completion_tokens": 3}
    if duration is not None:
        usage["duration"] = duration
    asr_post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://example.test/"),
        json={**asr_post.return_value.json(), "id": "asr-01", "usage": usage},
    )
    assert asyncio.run(tutor_asr.transcribe_reading_answer(_wav(bytes(6400)))) == ""
    write.assert_not_awaited()
    assert asyncio.run(tutor_asr.transcribe_reading_answer(_wav())) == "A puppy!"
    write.assert_awaited_once_with(
        source="reading", kind="asr", provider="dashscope", model="qwen3-asr-flash",
        session_id="", teacher="", request_id="asr-01", usage=usage,
        units=duration if duration is not None else 0.2, unit="seconds",
        **({"measured": False} if duration is None else {}),
    )
