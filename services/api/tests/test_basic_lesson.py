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


def test_compose_photo_lesson_uses_owned_parts_in_favorite_order(monkeypatch):
    from app.services import basic_lesson

    parts = {
        f"basic_{word}": {
            "user_id": 17,
            "material_type": "photo_part",
            "words": [word],
            "source": "deepseek",
            "script": {
                "explain_style": "zh_teacher",
                "segments": [{"node_id": "s1", "demo_text": word}],
            },
        }
        for word in ("kettle", "mug")
    }
    monkeypatch.setattr(basic_lesson.store, "get_lesson", parts.get)
    monkeypatch.setattr(basic_lesson.store, "save_lesson", lambda **lesson: lesson)
    params = dict(
        material_type="word", material_id="photo123", words=["mug", "kettle"],
        part_ids=["basic_mug", "basic_kettle"], explain_style="zh_teacher",
    )
    result = basic_lesson.compose_photo_lesson(user_id=17, **params)
    assert result["source"] == "photo_parts"
    assert [step["demo_text"] for step in result["segments"]] == ["mug", "kettle"]
    assert len({step["node_id"] for step in result["segments"]}) == 2
    with pytest.raises(basic_lesson.InvalidPhotoLessonParts):
        basic_lesson.compose_photo_lesson(user_id=18, **params)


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
    assert script["segments"][2]["mic_state"] == "off"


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
        props = schema["properties"]
        assert props["scene_list"]["minItems"] == 5
        assert props["scene_list"]["items"]["properties"]["mic_state"]["enum"] == ["on", "off"]
        assert {"vocab", "notes"} <= props.keys()
        return json.dumps({
            "title": "Local lesson",
            "scene_list": [
                {"type": "lecture", "narration": "示范"},
                {"type": "quiz_spoken", "demo_text": "Review this."},
                {"type": "lecture", "narration": "换个说法"},
                {"type": "quiz_translate", "question": {"prompt": "再复习一次"}},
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


def test_scrub_en_teacher_strips_board_gloss_keeps_vocab():
    scrubbed = basic_lesson._scrub_en_teacher_payload(
        {
            "title": "Tree lesson",
            "goal": "Say a tree sentence",
            "vocab": [{"word": "tree", "gloss": "树"}],
            "scene_list": [
                {
                    "title": "Meet the word",
                    "narration": "Look at this tree (树).",
                    "board": ["tree (树)", "a tree · 树"],
                    "question": {"prompt": "Say this sentence", "reference": "There is a tree."},
                }
            ],
        }
    )
    assert scrubbed is not None
    assert scrubbed["vocab"][0]["gloss"] == "树"
    scene = scrubbed["scene_list"][0]
    assert scene["narration"] == "Look at this tree."
    assert scene["board"] == ["tree", "a tree"]
    assert not basic_lesson._payload_has_cjk_speech(scrubbed)


def test_normalize_en_fallback_titles_have_no_cjk():
    payload = basic_lesson._normalize_llm_payload(
        {
            "title": "",
            "goal": "Practice",
            "scene_list": [
                {"type": "lecture", "narration": "Hello.", "board": ["hi"]},
                {"type": "quiz_spoken", "narration": "Say it.", "demo_text": "Hello."},
                {"type": "summary", "narration": "Done.", "board": []},
            ],
        },
        explain_style="en_teacher",
    )
    assert payload is not None
    assert not basic_lesson._has_cjk(payload["title"])
    assert all(not basic_lesson._has_cjk(s["title"]) for s in payload["scene_list"])


def test_payload_has_cjk_speech_ignores_vocab_gloss():
    assert not basic_lesson._payload_has_cjk_speech(
        {
            "title": "Tree lesson",
            "goal": "Say a tree sentence",
            "vocab": [{"word": "tree", "gloss": "树"}],
            "scene_list": [
                {
                    "title": "Meet the word",
                    "narration": "Look at this tree.",
                    "board": ["tree", "a tree"],
                    "question": {"prompt": "Say this sentence"},
                }
            ],
        }
    )
    assert basic_lesson._payload_has_cjk_speech(
        {
            "title": "Tree lesson",
            "scene_list": [
                {
                    "title": "认识用法",
                    "narration": "Look at this tree.",
                    "board": ["tree"],
                }
            ],
        }
    )
    assert basic_lesson._payload_has_cjk_speech(
        {
            "title": "Tree",
            "scene_list": [
                {
                    "title": "Meet",
                    "narration": "今天学 tree",
                    "board": ["tree"],
                }
            ],
        }
    )


def test_en_teacher_prompt_and_fallback_have_no_cjk_speech():
    assert "English-only" in basic_lesson._prompt_for_style("en_teacher")
    assert "中英夹杂" in basic_lesson._prompt_for_style("zh_teacher") or "中文" in basic_lesson._prompt_for_style(
        "zh_teacher"
    )
    scenes = basic_lesson._fallback_scenes(
        material_type="word",
        material_id="tree+bird",
        words=["tree", "bird"],
        explain_style="en_teacher",
    )
    assert not basic_lesson._payload_has_cjk_speech({"scene_list": scenes})
    cleaned = basic_lesson._scrub_en_teacher_payload({"scene_list": scenes})
    translation = next(row for row in scenes if row["type"] == "quiz_translate")
    cleaned_translation = next(
        row for row in cleaned["scene_list"] if row["type"] == "quiz_translate"
    )
    assert basic_lesson._has_cjk(translation["board"][0])
    assert cleaned_translation["board"] == translation["board"]
    assert cleaned_translation["question"]["prompt"] == translation["question"]["prompt"]
    script = adapt_scenes_to_dh_script(
        lesson_id="basic_en_1",
        title="Photo words",
        material_type="word",
        material_id="tree+bird",
        scene_list=scenes,
        words=["tree", "bird"],
        source="fallback",
        explain_style="en_teacher",
    )
    assert not basic_lesson._payload_has_cjk_speech(script)
    assert script["explain_style"] == "en_teacher"


@pytest.mark.asyncio
async def test_deeptutor_uses_en_prompt_for_en_teacher(monkeypatch):
    captured: dict[str, str] = {}

    monkeypatch.setattr(deeptutor, "endpoint", lambda: "ws://test/tutor")

    async def respond(url, messages, **_kwargs):
        captured["system"] = messages[0]["content"]
        return deeptutor.TurnResult(
            text=json.dumps(
                {
                    "title": "Tree lesson",
                    "goal": "Shadow one tree sentence",
                    "vocab": [{"word": "tree", "gloss": "树"}],
                    "notes": [{"text": "Stretch the vowel"}],
                    "scene_list": [
                        {
                            "type": "lecture",
                            "title": "Meet tree",
                            "narration": "Look at this tree.",
                            "board": ["tree"],
                            "demo_text": "There is a tree.",
                        },
                        {
                            "type": "quiz_spoken",
                            "title": "Shadow",
                            "narration": "Say it after me.",
                            "board": ["Shadow"],
                            "demo_text": "There is a tree.",
                            "question": {
                                "prompt": "Say this sentence",
                                "reference": "There is a tree.",
                            },
                        },
                        {
                            "type": "lecture",
                            "title": "More practice",
                            "narration": "Try bird next.",
                            "board": ["bird"],
                            "demo_text": "I see a bird.",
                        },
                        {
                            "type": "summary",
                            "title": "Wrap-up",
                            "narration": "Great work today.",
                            "board": ["tree", "bird"],
                            "demo_text": "",
                        },
                    ],
                }
            ),
            upstream_session_id="sess",
            capability="chat",
            status="completed",
        )

    monkeypatch.setattr(deeptutor, "ask", respond)
    # Avoid falling through to DeepSeek/local.
    monkeypatch.setattr(basic_lesson.settings, "tutor_ollama_base_url", "")
    lesson, source = await basic_lesson._generate_content(
        material_type="word",
        material_id="tree",
        words=["tree"],
        level="A2",
        extra_context="photo words",
        explain_style="en_teacher",
    )
    assert source == "deeptutor"
    assert lesson is not None
    assert "pure foreign teacher" in captured["system"].lower() or "English-only" in captured["system"]
    assert "中英夹杂" not in captured["system"]


@pytest.mark.asyncio
async def test_en_teacher_basic_lesson_api_has_no_cjk_speech():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900005555")
        headers = {"Authorization": f"Bearer {token}"}
        gen = await client.post(
            "/api/learn-loop/lessons/basic",
            headers=headers,
            json={
                "material_type": "word",
                "material_id": "tree+bird",
                "words": ["tree", "bird"],
                "explain_style": "en_teacher",
                "force_regenerate": True,
                "with_tts": False,
            },
        )
        assert gen.status_code == 200, gen.text
        body = gen.json()
        assert body["explain_style"] == "en_teacher"
        assert not basic_lesson._payload_has_cjk_speech(body.get("script"))
        for seg in body["script"]["segments"]:
            assert not basic_lesson._has_cjk(seg.get("narration") or "")
            assert not basic_lesson._has_cjk(seg.get("title") or "")


def test_adapt_quiz_express_and_photo_fallback():
    script = adapt_scenes_to_dh_script(
        lesson_id="basic_express_1",
        title="拍照识词课",
        material_type="word",
        material_id="photo:cat",
        scene_list=[
            {
                "id": "s1",
                "type": "lecture",
                "mic_state": "off",
                "title": "讲解",
                "narration": "这是一只猫",
                "board": ["cat"],
                "demo_text": "This is a cat.",
            },
            {
                "id": "s2",
                "type": "quiz_express",
                "mic_state": "on",
                "title": "用自己的话说",
                "narration": "可以说英语，不会的用中文",
                "board": ["试试说英语"],
                "question": {
                    "prompt": "用自己的话说",
                    "reference": "",
                    "score_mode": "express",
                    "quiz_type": "express",
                    "pass_score": 0,
                },
            },
        ],
        words=["cat"],
        source="test",
        explain_style="zh_teacher",
    )
    kinds = [s["kind"] for s in script["segments"]]
    assert "express" in kinds
    express = next(s for s in script["segments"] if s["kind"] == "express")
    assert express["mic_state"] == "on"
    assert express["question"]["score_mode"] == "express"
    assert express["question"]["quiz_type"] == "express"

    scenes = basic_lesson._fallback_scenes(
        material_type="word",
        material_id="photo:cat+tree",
        words=["cat", "tree"],
        explain_style="zh_teacher",
    )
    types = [str(s.get("type")) for s in scenes]
    assert "quiz_express" in types
    express_scene = next(s for s in scenes if s.get("type") == "quiz_express")
    assert "不地道" in express_scene["narration"] or "中文" in express_scene["narration"]
    assert express_scene["question"]["score_mode"] == "express"

