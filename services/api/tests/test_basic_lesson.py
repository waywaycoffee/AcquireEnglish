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


def test_shorten_hook_title_trims_filler():
    assert basic_lesson.shorten_hook_title("Tree: 从眼前这棵树说起") == "从这棵树说起"
    assert basic_lesson.shorten_hook_title("从这棵树说起") == "从这棵树说起"
    assert (
        basic_lesson.shorten_hook_title(
            "Look at this tree in front of you carefully today"
        )
        == "Look at this tree in front of you"
    )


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

    async def respond(url, messages, **_kwargs):
        assert url == "ws://test/tutor"
        assert messages[-1]["content"] == "请解释这个句子"
        assert messages[0]["role"] == "system"
        assert "【爱快英语·伴学人格】" in messages[0]["content"]
        return deeptutor.TurnResult(
            text="这是一个简单句。",
            upstream_session_id="sess_mock",
            capability="chat",
            status="completed",
        )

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
        other_token = await _sms_token(client, phone="13900003334")
        other_headers = {"Authorization": f"Bearer {other_token}"}
        denied = await client.get(
            f"/api/digital-human/scripts/{body['script_id']}", headers=other_headers,
        )
        assert denied.status_code == 404
        denied = await client.post(
            "/api/digital-human/sessions/start",
            headers=other_headers,
            json={"script_id": body["script_id"], "material_type": "chunk", "material_id": "it_turns_out"},
        )
        assert denied.status_code == 404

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


@pytest.mark.skipif(
    os.getenv("RUN_LOCAL_TUTOR_SMOKE") != "1",
    reason="Requires the workstation's running Ollama and installed tutor model",
)
@pytest.mark.asyncio
async def test_live_local_tutor_lesson(monkeypatch, tmp_path):
    config = basic_lesson.settings
    monkeypatch.setattr(config, "tutor_ollama_base_url", "http://127.0.0.1:11434")
    monkeypatch.setattr(config, "tutor_gpu_redis_url", "")
    monkeypatch.setattr(config, "tutor_gpu_lock_file", str(tmp_path / "tutor.lock"))
    monkeypatch.setattr(config, "tutor_ollama_timeout_seconds", 240)
    monkeypatch.setattr(config, "tutor_ollama_num_gpu", 0)
    material = {
        "material_type": "today_journey",
        "material_id": str(uuid.uuid4().int),
        "level": "A2",
        "words": ["borrow", "return"],
        "extra_context": "Lena borrows a book at the library and returns it on Friday.",
        "with_tts": False,
    }
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client)
        headers = {"Authorization": f"Bearer {token}"}
        response = await client.post(
            "/api/learn-loop/lessons/basic", json=material, headers=headers,
        )
        assert response.status_code == 200, response.text
        lesson = response.json()
        assert lesson["source"] == "qwen_local", lesson
        assert any(
            segment["mic_state"] == "on" and segment.get("question", {}).get("reference")
            for segment in lesson["script"]["segments"]
        )
        script_id = lesson["script_id"]
        reread = await client.get(
            f"/api/learn-loop/lessons/basic/{script_id}", headers=headers,
        )
        assert reread.status_code == 200, reread.text
        cached = await client.post(
            "/api/learn-loop/lessons/basic", json=material, headers=headers,
        )
        assert cached.json()["cached"] and cached.json()["script_id"] == script_id
        session = await client.post(
            "/api/digital-human/sessions/start",
            headers=headers,
            json={
                "script_id": script_id,
                "material_type": material["material_type"],
                "material_id": material["material_id"],
                "mode": "simplex",
            },
        )
        assert session.status_code == 200, session.text


@pytest.mark.asyncio
async def test_today_lesson_does_not_cache_failed_generation(monkeypatch):
    async def unavailable(**_kwargs):
        return None, "qwen_local"

    monkeypatch.setattr(basic_lesson, "_generate_content", unavailable)
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client)
        headers = {"Authorization": f"Bearer {token}"}
        material = {"material_type": "today_journey", "material_id": "8317"}
        result = await client.post(
            "/api/learn-loop/lessons/basic", headers=headers, json=material,
        )
        assert result.status_code == 503, result.text
        status = await client.get(
            "/api/learn-loop/lessons/basic/today", headers=headers, params=material,
        )
        assert status.status_code == 404


@pytest.mark.asyncio
async def test_private_tutor_does_not_silent_fallback(monkeypatch):
    async def unavailable(**_kwargs):
        return None, "deepseek"

    monkeypatch.setattr(basic_lesson, "_generate_content", unavailable)
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900004444")
        headers = {"Authorization": f"Bearer {token}"}
        material = {
            "material_type": "private_tutor",
            "material_id": "daily_oral_20260302_cafe_order",
            "words": ["order", "latte", "receipt"],
            "with_tts": False,
        }
        result = await client.post(
            "/api/learn-loop/lessons/basic", headers=headers, json=material,
        )
        assert result.status_code == 503, result.text
        assert "请稍后重试" in result.json().get("detail", "")


def test_build_replay_pack_derives_vocab_and_notes():
    pack = basic_lesson.build_replay_pack(
        title="咖啡店点单",
        goal="能礼貌点单",
        words=["latte", "order"],
        scene_list=[
            {
                "type": "lecture",
                "title": "点单句型",
                "narration": "先说 I'd like…",
                "demo_text": "I'd like a latte, please.",
                "board": ["coffee", "milk"],
            },
            {
                "type": "quiz_spoken",
                "title": "跟读",
                "narration": "跟读这句",
                "demo_text": "I'd like a latte, please.",
            },
            {"type": "summary", "title": "小结", "narration": "带走 latte"},
        ],
        llm_payload={
            "vocab": [{"word": "latte", "gloss": "拿铁"}],
            "notes": [{"text": "点单句型：I'd like a ..., please."}],
        },
        duration_sec=1680,
    )
    assert pack["focus_sentence_en"].startswith("I'd like")
    assert pack["vocab"][0]["word"] == "latte"
    assert pack["notes"]
    assert pack["providers"]["lesson_plan"].startswith("deeptutor")
