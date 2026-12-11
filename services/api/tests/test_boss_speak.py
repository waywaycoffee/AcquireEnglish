"""Boss 中译英判题：归一化、中文标记、通道失败降级。"""

import os

os.environ.setdefault("DATABASE_URL", "sqlite+aiosqlite:///./test_boss_speak.db")
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"

import pytest

from app.services import boss_speak as svc


MODEL = "Reading every day does me a lot of good."


def test_normalize_clean_answer():
    out = svc.normalize_grade(
        {
            "meaning_status": "correct",
            "form_status": "ok",
            "error_tags": [],
            "model_sentence": MODEL,
            "praise": "Nice",
        },
        model_sentence=MODEL,
        spoken_text="Reading every day does me a lot of good.",
    )
    assert out["meaning"] == "correct"
    assert out["form"] == "ok"
    assert out["is_chinese"] is False
    assert out["source"] == "llm"
    assert out["corrected"] == MODEL


def test_normalize_minor_error_maps():
    out = svc.normalize_grade(
        {"meaning_status": "correct", "form_status": "minor", "error_tags": ["tense"]},
        model_sentence=MODEL,
        spoken_text="Reading every day do me a lot of good.",
    )
    assert out["form"] == "minor_error"
    assert out["error_tags"] == ["tense"]


def test_chinese_answer_forces_heavy_form():
    out = svc.normalize_grade(
        {"meaning_status": "correct", "form_status": "ok"},
        model_sentence=MODEL,
        spoken_text="每天读书对我很有好处",
    )
    assert out["is_chinese"] is True
    assert out["form"] == "heavy_error"
    assert "spoke_chinese" in out["error_tags"]
    # 说中文但语义说到要点，语义仍记 correct（懂意思，只是没说出来）
    assert out["meaning"] == "correct"


def test_unknown_fields_degrade_safely():
    out = svc.normalize_grade(
        {"meaning_status": "weird", "form_status": "weird"},
        model_sentence=MODEL,
        spoken_text="something else entirely",
    )
    assert out["meaning"] in {"correct", "partial", "wrong"}
    assert out["form"] == "heavy_error"


@pytest.mark.asyncio
async def test_grade_falls_back_when_channels_down(monkeypatch):
    async def _boom(_system, _user):
        return None

    monkeypatch.setattr(svc.rc, "judge_with_system", _boom)
    out = await svc.grade_answer(
        prompt_zh="用 benefit 说：每天读书对你很有好处。",
        model_sentence="Reading every day benefits you a lot.",
        target_word="benefit",
        spoken_text="Reading every day benefits you a lot.",
    )
    assert out["source"] == "local"
    assert out["meaning"] == "correct"
    assert out["form"] == "ok"


@pytest.mark.asyncio
async def test_grade_chinese_fallback_is_penalizable(monkeypatch):
    async def _boom(_system, _user):
        return None

    monkeypatch.setattr(svc.rc, "judge_with_system", _boom)
    out = await svc.grade_answer(
        prompt_zh="用 benefit 说：每天读书对你很有好处。",
        model_sentence="Reading every day benefits you a lot.",
        target_word="benefit",
        spoken_text="每天读书对你很有好处",
    )
    assert out["is_chinese"] is True
    assert out["form"] == "heavy_error"
    assert "spoke_chinese" in out["error_tags"]


@pytest.mark.asyncio
async def test_grade_uses_llm_payload(monkeypatch):
    async def _ok(_system, _user):
        return {"meaning_status": "correct", "form_status": "minor_error",
                "error_tags": ["article"], "model_sentence": MODEL, "praise": "好"}

    monkeypatch.setattr(svc.rc, "judge_with_system", _ok)
    out = await svc.grade_answer(
        prompt_zh="每天读书对我很有好处。",
        model_sentence=MODEL,
        target_word="reading",
        spoken_text="Reading every day do me a lot of good.",
    )
    assert out["source"] == "llm"
    assert out["form"] == "minor_error"
    assert out["corrected"] == MODEL


@pytest.mark.asyncio
async def test_judge_endpoint_requires_auth_and_grades(monkeypatch):
    from httpx import ASGITransport, AsyncClient

    import app.models  # noqa: F401
    from app.database import Base, engine
    from app.main import app as fastapi_app

    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)

    async def _ok(_system, _user):
        return {"meaning_status": "correct", "form_status": "ok",
                "model_sentence": MODEL, "error_tags": []}

    monkeypatch.setattr(svc.rc, "judge_with_system", _ok)

    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        body = {
            "prompt_zh": "每天读书对我很有好处。",
            "model_sentence": MODEL,
            "spoken_text": MODEL,
            "target_word": "reading",
        }
        deny = await client.post("/api/boss-speak/judge", json=body)
        assert deny.status_code in {401, 403}

        send = await client.post("/api/auth/sms/send", json={"phone": "13900000123"})
        assert send.status_code == 200, send.text
        code = send.json().get("debug_code") or "123456"
        login = await client.post(
            "/api/auth/sms/login", json={"phone": "13900000123", "code": code}
        )
        assert login.status_code == 200, login.text
        headers = {"Authorization": f"Bearer {login.json()['access_token']}"}

        ok = await client.post("/api/boss-speak/judge", json=body, headers=headers)
        assert ok.status_code == 200, ok.text
        data = ok.json()
        assert data["meaning"] == "correct"
        assert data["form"] == "ok"
        assert data["source"] == "llm"
