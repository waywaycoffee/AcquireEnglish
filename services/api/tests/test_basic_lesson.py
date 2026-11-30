"""Basic lesson: scene adapter + API generate (fallback when no DeepSeek)."""

from __future__ import annotations

import atexit
import json
import os
import tempfile
import uuid
from pathlib import Path

_TEST_DB = (
    Path(tempfile.gettempdir())
    / f"test_basic_lesson_{os.getpid()}_{uuid.uuid4().hex}.db"
)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TEST_DB.as_posix()}"
os.environ["AUTH_SMS_MOCK"] = "true"
_MEDIA = Path(tempfile.gettempdir()) / f"basic_lesson_media_{os.getpid()}"
_MEDIA.mkdir(parents=True, exist_ok=True)
os.environ["MEDIA_CACHE_DIR"] = str(_MEDIA)


def _cleanup() -> None:
    for suffix in ("", "-wal", "-shm", "-journal"):
        path = Path(str(_TEST_DB) + suffix)
        try:
            path.unlink(missing_ok=True)
        except OSError:
            pass


atexit.register(_cleanup)

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app
from app.services import basic_lesson
from app.services import deeptutor
from app.services import learn_loop
from app.services.basic_lesson import adapt_scenes_to_dh_script


async def _reset_sqlite_schema() -> None:
    await engine.dispose()
    _cleanup()
    async with engine.begin() as conn:
        await conn.run_sync(lambda c: Base.metadata.create_all(c, checkfirst=True))


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    await _reset_sqlite_schema()
    yield
    await engine.dispose()


async def _sms_token(client: AsyncClient, phone: str = "13900003333") -> str:
    send = await client.post("/api/auth/sms/send", json={"phone": phone})
    assert send.status_code == 200, send.text
    code = send.json().get("debug_code") or "123456"
    login = await client.post(
        "/api/auth/sms/login",
        json={"phone": phone, "code": code},
    )
    assert login.status_code == 200, login.text
    return login.json()["access_token"]


def test_adapt_lecture_and_spoken():
    script = adapt_scenes_to_dh_script(
        lesson_id="basic_test1",
        title="测试课",
        material_type="chunk",
        material_id="it_turns_out",
        scene_list=[
            {
                "id": "s1",
                "type": "lecture",
                "mic_state": "off",
                "title": "讲解",
                "narration": "今天学 it turns out",
                "board": ["原来"],
                "demo_text": "It turns out that he was right.",
            },
            {
                "id": "s2",
                "type": "quiz_spoken",
                "mic_state": "on",
                "title": "跟读",
                "narration": "请跟读",
                "demo_text": "It turns out that he was right.",
                "question": {
                    "prompt": "请跟读",
                    "reference": "It turns out that he was right.",
                    "score_mode": "pronunciation",
                    "pass_score": 80,
                },
            },
            {
                "id": "s3",
                "type": "quiz_choice",
                "title": "轻问",
                "narration": "怎么说「原来我错了」？",
                "demo_text": "It turns out that I was wrong.",
            },
        ],
        words=["turns", "out"],
        source="test",
    )
    kinds = [s["kind"] for s in script["segments"]]
    assert kinds[0] == "explain"
    assert kinds[1] == "shadow"
    assert kinds[2] == "quiz"
    assert script["script_id"] == "basic_test1"
    assert script["segments"][0]["mic_state"] == "off"
    assert script["segments"][1]["mic_state"] == "on"
    assert script["segments"][2]["mic_state"] == "on"


@pytest.mark.parametrize(
    "event",
    ["basic_lesson_generated", "basic_lesson_complete", "dh_session_complete", "dh_read_score"],
)
def test_lesson_activity_without_recall_evidence_does_not_grade_fsrs(event):
    assert learn_loop._fsrs_hint(
        event, {"material_id": "1234", "words": ["review"], "score": 96}
    ) is None


@pytest.mark.asyncio
async def test_basic_lesson_uses_local_generator_when_configured(monkeypatch):
    monkeypatch.setattr(basic_lesson.settings, "tutor_ollama_base_url", "http://127.0.0.1:11434")

    async def local_turn(system, user, *, schema):
        assert "scene_list" in system
        assert "review sample" in user
        assert schema["properties"]["scene_list"]["minItems"] == 4
        return json.dumps({
            "title": "Local lesson",
            "scene_list": [
                {"type": "lecture", "narration": "示范"},
                {"type": "quiz_spoken", "demo_text": "Review this."},
                {"type": "lecture", "narration": "换个说法"},
                {"type": "summary", "narration": "小结"},
            ],
        })

    monkeypatch.setattr(basic_lesson.tutor_local_model, "generate_json", local_turn)
    result, source = await basic_lesson._generate_content(
        material_type="today_journey",
        material_id="1234",
        words=["review"],
        level="A2",
        extra_context="review sample",
    )
    assert source == "qwen_local"
    assert result is not None and result["title"] == "Local lesson"


@pytest.mark.asyncio
async def test_tutor_ask_routes_to_configured_engine(monkeypatch):
    monkeypatch.setattr(deeptutor, "endpoint", lambda: "ws://test/tutor")

    async def respond(url, messages):
        assert url == "ws://test/tutor"
        assert messages[-1]["content"] == "请解释这个句子"
        return "这是一个简单句。"

    monkeypatch.setattr(deeptutor, "ask", respond)
    async with AsyncClient(
        transport=ASGITransport(app=fastapi_app), base_url="http://test"
    ) as client:
        token = await _sms_token(client)
        result = await client.post(
            "/api/learn-loop/tutor/ask",
            headers={"Authorization": f"Bearer {token}"},
            json={"message": "请解释这个句子"},
        )
    assert result.status_code == 200, result.text
    assert result.json()["source"] == "deeptutor"


@pytest.mark.asyncio
async def test_create_basic_lesson_and_start_session():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client)
        headers = {"Authorization": f"Bearer {token}"}

        # Force no DeepSeek → fallback template still usable.
        gen = await client.post(
            "/api/learn-loop/lessons/basic",
            headers=headers,
            json={
                "material_type": "chunk",
                "material_id": "it_turns_out",
                "words": ["turns", "out"],
                "force_regenerate": True,
                "with_tts": False,
            },
        )
        assert gen.status_code == 200, gen.text
        body = gen.json()
        assert body["lesson_id"]
        assert body["script_id"] == body["lesson_id"]
        script = body["script"]
        assert isinstance(script.get("segments"), list)
        assert len(script["segments"]) >= 3

        # Persist lookup
        got = await client.get(
            f"/api/learn-loop/lessons/basic/{body['lesson_id']}",
            headers=headers,
        )
        assert got.status_code == 200, got.text

        # DH session can resolve generated script_id (quota consumed here).
        start = await client.post(
            "/api/digital-human/sessions/start",
            headers=headers,
            json={
                "material_type": "chunk",
                "material_id": "it_turns_out",
                "script_id": body["lesson_id"],
                "mode": "simplex",
            },
        )
        assert start.status_code == 200, start.text
        session = start.json()["session"]
        node_id = script["segments"][0]["node_id"]
        done = await client.post(
            f"/api/digital-human/sessions/{session['session_id']}/complete-node",
            headers=headers,
            json={"node_id": node_id},
        )
        assert done.status_code == 200, done.text
