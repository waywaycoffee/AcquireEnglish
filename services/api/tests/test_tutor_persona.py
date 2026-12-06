"""Tutor persona: shared system prompt + DeepTutor message wrap."""

import json

import pytest

from app.services import deeptutor, tutor_persona


def test_build_chat_system_contains_marker_and_guidance():
    system = tutor_persona.build_chat_system(
        context_lines=["当前素材：word/hello"]
    )
    assert tutor_persona.PERSONA_MARKER in system
    assert "具体表扬努力与进步" in system
    assert "word/hello" in system


def test_apply_persona_to_messages_inserts_when_missing():
    messages = [{"role": "user", "content": "解释 turn out"}]
    wrapped = tutor_persona.apply_persona_to_messages(messages)
    assert wrapped[0]["role"] == "system"
    assert tutor_persona.PERSONA_MARKER in wrapped[0]["content"]
    assert wrapped[-1]["content"] == "解释 turn out"


def test_apply_persona_idempotent_when_marker_present():
    system = tutor_persona.build_chat_system()
    messages = [
        {"role": "system", "content": system},
        {"role": "user", "content": "hi"},
    ]
    wrapped = tutor_persona.apply_persona_to_messages(messages)
    assert wrapped == messages


def test_followups_prefers_question_chips():
    chips = tutor_persona.followups_for_turn(
        reply="你觉得这两个搭配最主要的区别是什么？",
        user_message="有什么区别",
    )
    assert len(chips) == 2
    assert chips[0] in {"我大概懂了", "还不太懂，再讲讲"}


@pytest.mark.asyncio
async def test_deeptutor_ask_wraps_persona_in_start_turn(monkeypatch):
    captured: dict = {}

    async def fake_run(url, payload):
        captured["content"] = payload.get("content")
        return deeptutor.TurnResult(
            text="ok",
            upstream_session_id=None,
            capability="chat",
            status="completed",
        )

    monkeypatch.setattr(deeptutor, "run_turn", fake_run)
    await deeptutor.ask(
        "ws://mock",
        [{"role": "user", "content": "请举例"}],
    )
    body = json.loads(captured["content"])
    assert body[0]["role"] == "system"
    assert tutor_persona.PERSONA_MARKER in body[0]["content"]