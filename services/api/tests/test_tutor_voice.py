"""Tutor voice: persona TTS text + ask response TTS hook (mocked)."""

import pytest

from app.services import tutor_persona
from app.services.tutor_reply_tts import attach_reply_audio


def test_tutor_voice_style_and_tts_voice():
    from app.config import settings

    assert tutor_persona.normalize_voice_style("native_teacher") == "native_teacher"
    assert tutor_persona.normalize_voice_style("bogus") == "cn_teacher"
    assert (
        tutor_persona.tts_voice_for_style("cn_teacher", settings=settings)
        == "longanfengyue"
    )
    native = tutor_persona.tts_voice_for_style("native_teacher", settings=settings)
    assert native == "longxiaocheng_v3.1"


def test_first_spoken_chunk_limits_sentences():
    long = "第一句还行。第二句补充。第三句应该被截掉。" + "x" * 200
    chunk = tutor_persona.first_spoken_chunk(long, max_chars=120, max_sentences=2)
    assert "第一句" in chunk
    assert "第三句" not in chunk
    assert len(chunk) <= 120


def test_text_for_tts_strips_markdown_and_ui_hints():
    raw = "## 重点\nIt **turns** out fine.\n可点「继续语音课」练开口。"
    spoken = tutor_persona.text_for_tts(raw)
    assert "It turns out fine" in spoken
    assert "可点" not in spoken
    assert "#" not in spoken


@pytest.mark.asyncio
async def test_attach_reply_audio_no_key(monkeypatch):
    from app.config import settings

    monkeypatch.setattr(settings, "dashscope_api_key", "", raising=False)
    out = await attach_reply_audio(
        user_id=1,
        session_id="s1",
        material_id="hello",
        reply_text="很好，我们继续。",
    )
    assert out.get("audio_url") == ""
    assert out.get("tts_error") == "no_dashscope"


@pytest.mark.asyncio
async def test_tutor_ask_returns_audio_fields(monkeypatch):
    from httpx import ASGITransport, AsyncClient

    from app.main import app as fastapi_app

    async def fake_tts(**_kwargs):
        return {
            "audio_url": "https://cdn.example.com/misc/tutor_reply/u1/a.mp3",
            "audio_base64": "aGVsbG8=",
            "timings": {"tts_ms": 12, "oss_ms": 0, "total_ms": 15},
        }

    monkeypatch.setattr(
        "app.routers.learn_loop.attach_reply_audio",
        fake_tts,
    )
    monkeypatch.setattr(
        "app.routers.learn_loop.deeptutor.endpoint",
        lambda: "",
    )
    monkeypatch.setattr(
        "app.routers.learn_loop.resolve_deepseek",
        lambda: {},
    )

    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        from tests.test_basic_lesson import _sms_token

        token = await _sms_token(client)
        res = await client.post(
            "/api/learn-loop/tutor/ask",
            headers={"Authorization": f"Bearer {token}"},
            json={"message": "解释 turn out", "with_tts": True},
        )
    assert res.status_code == 200, res.text
    body = res.json()
    assert body.get("audio_url", "").startswith("https://")
    assert body.get("audio_base64")
    assert body.get("timings", {}).get("tts_ms") == 12
    assert "followups" in body