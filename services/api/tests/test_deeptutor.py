import json

import pytest
from websockets.asyncio.server import serve

from app.services import deeptutor
from app.services.deeptutor import (
    DeepTutorUnavailable,
    TurnResult,
    build_start_turn_payload,
    parse_audio_overview_payload,
    parse_mastery_path_payload,
    parse_oral_practice_payload,
    parse_quiz_payload,
    run_turn,
)


def test_build_start_turn_payload_session_and_capability():
    payload = build_start_turn_payload(
        capability="chat",
        content="hi",
        upstream_session_id="sess_upstream",
        reading_material_id="mat_1",
        reading_viewport={"selection": "Hello world"},
    )
    assert payload["type"] == "start_turn"
    assert payload["protocol_version"] == "2.0"
    assert payload["capability"] == "chat"
    assert payload["session_id"] == "sess_upstream"
    assert payload["reading_material_id"] == "mat_1"
    assert payload["reading_viewport"]["selection"] == "Hello world"


def test_parse_quiz_payload_json_array():
    text = json.dumps(
        [
            {
                "stem": "What does turn out mean?",
                "answer": "B",
                "options": ["A", "B", "C", "D"],
            }
        ],
        ensure_ascii=False,
    )
    rows = parse_quiz_payload(text)
    assert len(rows) == 1
    assert rows[0]["stem"].startswith("What does")
    assert rows[0]["item_type"] == "mcq"
    assert len(rows[0]["payload"]["options"]) == 4


def test_parse_quiz_payload_ndjson():
    text = '{"question": "Q1", "answer": "yes"}\n{"question": "Q2", "answer": "no"}'
    rows = parse_quiz_payload(text)
    assert len(rows) == 2


@pytest.mark.asyncio
@pytest.mark.parametrize("terminal_status", ["completed", "failed"])
async def test_deeptutor_turn(terminal_status):
    messages = [{"role": "user", "content": "Explain this sentence."}]
    upstream = "sess_ae_mapped"

    async def engine(socket):
        request = json.loads(await socket.recv())
        assert request["type"] == "start_turn"
        assert request["protocol_version"] == "2.0"
        assert request["capability"] == "chat"
        assert request["session_id"] == upstream
        assert json.loads(request["content"]) == messages
        for chunk in ("English ", "example"):
            await socket.send(json.dumps({"type": "content", "content": chunk}))
        await socket.send(
            json.dumps(
                {
                    "type": "done",
                    "session_id": "sess_dt_new",
                    "metadata": {"status": terminal_status},
                }
            )
        )

    async with serve(engine, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        url = f"ws://127.0.0.1:{port}/ws"
        payload = build_start_turn_payload(
            capability="chat",
            content=json.dumps(messages, ensure_ascii=False),
            upstream_session_id=upstream,
        )
        if terminal_status == "completed":
            result = await run_turn(url, payload)
            assert isinstance(result, TurnResult)
            assert result.text == "English example"
            assert result.upstream_session_id == "sess_dt_new"
        else:
            with pytest.raises(DeepTutorUnavailable):
                await run_turn(url, payload)


@pytest.mark.asyncio
async def test_deeptutor_ask_questions_capability():
    async def engine(socket):
        request = json.loads(await socket.recv())
        assert request["capability"] == "ask_questions"
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        [{"stem": "Fill in", "answer": "x"}], ensure_ascii=False
                    ),
                }
            )
        )
        await socket.send(
            json.dumps({"type": "done", "metadata": {"status": "completed"}})
        )

    async with serve(engine, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        url = f"ws://127.0.0.1:{port}/ws"
        turn = await deeptutor.ask_questions_turn(
            url, prompt="Make 1 question", reading_material_id="chunk_1"
        )
        assert turn.text.startswith("[")
        items = parse_quiz_payload(turn.text)
        assert items[0]["stem"] == "Fill in"


def test_parse_mastery_path_json():
    payload = {
        "title": "CET4 sprint",
        "summary": "8 weeks",
        "stages": [
            {
                "name": "Week 1",
                "days": 7,
                "focus_words": ["abandon", "ability"],
                "tasks": ["听写", "跟读"],
            }
        ],
    }
    parsed = parse_mastery_path_payload(json.dumps(payload, ensure_ascii=False))
    assert parsed["title"] == "CET4 sprint"
    assert len(parsed["stages"]) == 1
    assert parsed["stages"][0]["focus_words"][0] == "abandon"


def test_parse_oral_practice_json():
    text = json.dumps(
        {
            "sentence": "It turns out we need more practice.",
            "hint_zh": "注意连读",
            "focus_words": ["turns out"],
        },
        ensure_ascii=False,
    )
    parsed = parse_oral_practice_payload(text)
    assert "turns out" in parsed["sentence"]
    assert parsed["hint_zh"]


def test_parse_audio_overview_json():
    text = json.dumps(
        {"outline": "Intro", "sections": [{"title": "A", "summary": "B"}]},
        ensure_ascii=False,
    )
    parsed = parse_audio_overview_payload(text)
    assert parsed["outline"] == "Intro"
    assert parsed["sections"][0]["title"] == "A"


@pytest.mark.asyncio
async def test_mastery_path_turn_ws(monkeypatch):
    async def engine(socket):
        request = json.loads(await socket.recv())
        assert request["capability"] == "mastery_path"
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        {
                            "title": "Path",
                            "summary": "ok",
                            "stages": [],
                        },
                        ensure_ascii=False,
                    ),
                }
            )
        )
        await socket.send(
            json.dumps({"type": "done", "metadata": {"status": "completed"}})
        )

    async with serve(engine, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        url = f"ws://127.0.0.1:{port}/ws"
        parsed, turn = await deeptutor.mastery_path_turn(url, prompt="plan")
        assert turn.capability == "mastery_path"
        assert parsed["title"] == "Path"


def test_endpoint_unset(monkeypatch):
    monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", "")
    assert deeptutor.endpoint() == ""
    assert deeptutor.is_configured() is False
    with pytest.raises(deeptutor.DeepTutorNotConfigured):
        deeptutor.require_endpoint()