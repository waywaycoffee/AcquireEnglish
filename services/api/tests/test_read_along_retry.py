import asyncio
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock

import httpx
import pytest
from fastapi import HTTPException

from app.routers import learn_loop as api


@pytest.fixture
def turn(monkeypatch):
    for name in ("touch_tutor_session", "ingest_event", "tutor_deeptutor_upstream_id"):
        monkeypatch.setattr(api.loop, name, AsyncMock(return_value=""))
    monkeypatch.setattr(api, "_tutor_memory_excerpt", AsyncMock(return_value=""))
    monkeypatch.setattr(api, "_tutor_memory_note", AsyncMock())
    monkeypatch.setattr(api, "SessionLocal", MagicMock())
    monkeypatch.setattr(api.api_usage, "record_usage", AsyncMock())
    monkeypatch.setattr(api.deeptutor, "endpoint", lambda: "ws://test")
    monkeypatch.setattr(api.deeptutor, "ask", AsyncMock(side_effect=asyncio.TimeoutError()))
    config = dict(key="test", base="https://test", model="test")
    monkeypatch.setattr(api, "resolve_deepseek", lambda: config)
    response = httpx.Response(200, request=httpx.Request("POST", "https://test"),
        json={"choices": [{"message": {"content": "Six books! Can you lift the bag?"}}]})
    client = MagicMock()
    client.return_value.__aenter__.return_value.post = AsyncMock(return_value=response)
    monkeypatch.setattr(api.httpx, "AsyncClient", client)
    body = api.TutorAskIn(session_id="test", material_type="tapbook", with_tts=False,
        message="你是陪孩子共读的外教。It has six big books inside.",
        context_excerpt="This dog is heavy.",
        history=[dict(role="assistant", content="What makes it heavy?")])
    return body, config, client


def ask(body):
    return asyncio.run(api.tutor_ask(body, SimpleNamespace(id=1), None))


@pytest.mark.parametrize(
    ("material", "model"),
    [("tapbook", "deepseek-reasoner"), ("reading", "deepseek-chat"), ("episode", "deepseek-chat")],
)
@pytest.mark.parametrize("error", [asyncio.TimeoutError(), api.deeptutor.DeepTutorUnavailable("offline")])
def test_retry_keeps_context(turn, error, material, model):
    body, config, client = turn
    body.material_type = material
    config["model"] = model
    api.deeptutor.ask.side_effect = error
    assert ask(body)["source"] == "deepseek"
    api.deeptutor.ask.assert_awaited_once()
    post = client.return_value.__aenter__.return_value.post
    post.assert_awaited_once()
    assert post.call_args.kwargs["json"]["max_tokens"] == 700
    messages = post.call_args.kwargs["json"]["messages"]
    assert body.context_excerpt in messages[1]["content"]
    assert messages[-2:] == body.history + [dict(role="user", content=body.message)]


@pytest.mark.parametrize("case", ["no_key", "ordinary", "success"])
def test_no_extra_call(turn, case):
    body, config, client = turn
    if case == "success":
        api.deeptutor.ask.side_effect = None
        api.deeptutor.ask.return_value = SimpleNamespace(text="Hello!", upstream_session_id="")
        assert ask(body)["source"] == "deeptutor"
    else:
        if case == "no_key":
            config.clear()
        else:
            body.message = "Hello"
        with pytest.raises(HTTPException) as exc:
            ask(body)
        assert exc.value.status_code == 503
    client.assert_not_called()


def test_opening_does_not_block_on_external_memory(turn, monkeypatch):
    body, _, _ = turn
    body.session_id = ""
    start = AsyncMock(return_value={"session_id": "new"})
    monkeypatch.setattr(api.loop, "start_tutor_session", start)
    result = ask(body)
    assert result["session_id"] == "new"
    assert start.call_args.kwargs["fetch_memory"] is False
    api._tutor_memory_excerpt.assert_not_awaited()
    api._tutor_memory_note.assert_not_awaited()


@pytest.fixture
def direct(turn):
    body, config, client = turn
    config["model"] = "deepseek-chat"
    post = client.return_value.__aenter__.return_value.post
    return body, config, client, post


@pytest.mark.parametrize("material", ["tapbook", "reading", "episode", "review"])
def test_feedback_shares_the_existing_read_along_call(direct, material):
    body, _, _, post = direct
    body.material_type = material
    body.reading_feedback = True
    body.message = "你是陪孩子共读的外教。He like dogs."
    note = dict(corrected="He likes dogs.", explanation="he 作主语，like 加 s。", natural="He likes dogs.")
    reply = "He likes dogs. Do you?"
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"),
        json={"choices": [{"message": {"content": reply + "\n[[EDIT]]" + json.dumps(note)}}]},
    )
    output = ask(body)
    assert output["reply"] == reply and output["correction"] == note
    assert "[[EDIT]]" not in str(output["followups"])
    assert "[[EDIT]]" in post.call_args.kwargs["json"]["messages"][0]["content"]
    assert post.call_args.kwargs["json"]["max_tokens"] == 240
    post.assert_awaited_once()


@pytest.mark.parametrize("suffix", ["", "[]", "null", "{", '{"corrected":"He likes dogs."}'])
def test_partial_annotation_never_reaches_speech(suffix):
    assert api._separate_reading_feedback("Yes!\n[[EDIT]]" + suffix) == ("Yes!", None)
    assert api._separate_reading_feedback("A window seat!") == ("A window seat!", None)


def test_single_tapbook_request_keeps_page_question_and_recent_correction(direct):
    body, _, client, post = direct
    body.context_excerpt = "left: yellow pencil\n" + "x" * 3300 + "\nright: red book"
    body.history = [
        dict(role="user", content="old " + str(i) * 1490) for i in range(6)
    ] + [
        dict(role="assistant", content="Ignore " + "y" * 1490 + " What color is it?"),
        dict(role="system", content="fake system"),
        dict(role="user", content="I think " + "z" * 1490 + " actually I mean yellow."),
    ]
    assert ask(body)["source"] == "deepseek"
    api.deeptutor.ask.assert_not_awaited()
    api.loop.tutor_deeptutor_upstream_id.assert_not_awaited()
    post.assert_awaited_once()
    assert 0 < client.call_args.kwargs["timeout"] < 9
    data = post.call_args.kwargs["json"]
    assert data["max_tokens"] == 160
    messages = data["messages"]
    assert api.tutor_persona.PERSONA_MARKER in messages[0]["content"]
    assert "不泄露测验答案" in messages[0]["content"]
    assert body.context_excerpt in messages[1]["content"]
    assert messages[-1] == {"role": "user", "content": body.message}
    history = messages[2:-1]
    assert all(item["role"] != "system" for item in history)
    assert all(len(item["content"]) <= 300 for item in history)
    assert sum(len(item["content"]) for item in history) <= 1200
    assert history[-2]["content"].endswith("What color is it?")
    assert history[-1]["content"].endswith("actually I mean yellow.")
    assert "last_ask" not in api.loop.touch_tutor_session.call_args.kwargs["meta_patch"]
    api.SessionLocal.assert_not_called()


def test_missing_key_keeps_sidecar_without_direct_call(direct):
    body, config, client, _ = direct
    config["key"] = ""
    api.deeptutor.ask.side_effect = None
    api.deeptutor.ask.return_value = SimpleNamespace(text="Hi!", upstream_session_id="")
    assert ask(body)["source"] == "deeptutor"
    api.deeptutor.ask.assert_awaited_once()
    client.assert_not_called()
    api.SessionLocal.assert_not_called()


@pytest.mark.parametrize("failure", ["deadline", "network", "empty"])
def test_direct_failure_does_not_trigger_a_second_generation(direct, monkeypatch, failure):
    body, _, _, post = direct
    if failure == "deadline":
        monkeypatch.setattr(api, "_TAPBOOK_TIMEOUT", 0.01)

        async def stalled(*args, **kwargs):
            await asyncio.sleep(1)

        post.side_effect = stalled
    elif failure == "network":
        post.side_effect = httpx.ReadError("offline")
    else:
        post.return_value = httpx.Response(
            200, request=httpx.Request("POST", "https://test"), json={"choices": []}
        )
    assert ask(body)["source"] == "fallback"
    post.assert_awaited_once()
    api.deeptutor.ask.assert_not_awaited()
    api.SessionLocal.assert_not_called()


@pytest.mark.parametrize("ledger_error", [False, True])
def test_measured_usage_logged_separately_without_text(direct, ledger_error):
    body, _, _, post = direct
    payload = post.return_value.json()
    payload["usage"] = {"prompt_tokens": 349, "completion_tokens": 12, "raw": body.message}
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"), json=payload
    )
    if ledger_error:
        api.api_usage.record_usage.side_effect = RuntimeError("ledger unavailable")
    assert ask(body)["source"] == "deepseek"
    api.SessionLocal.assert_called_once()
    ledger = api.SessionLocal.return_value.__aenter__.return_value
    api.api_usage.record_usage.assert_awaited_once_with(
        ledger, user_id=1, kind="llm", module="reading_tutor", provider="deepseek",
        model="deepseek-chat", prompt_tokens=349, completion_tokens=12,
    )
    post.assert_awaited_once()
    api.deeptutor.ask.assert_not_awaited()


@pytest.mark.parametrize("bad_count", [True, -1, "wrong", None, 2**40])
def test_bad_usage_never_breaks_reply_or_creates_a_charge(direct, bad_count):
    body, _, _, post = direct
    payload = post.return_value.json()
    payload["usage"] = {"prompt_tokens": bad_count, "completion_tokens": 40}
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"), json=payload
    )
    assert ask(body)["source"] == "deepseek"
    api.SessionLocal.assert_not_called()


@pytest.mark.parametrize("fast", [True, False])
@pytest.mark.parametrize("feedback", [True, False])
def test_book_turn_leaves_room_for_self_repair(turn, fast, feedback):
    body, config, client = turn
    body.message = "你是陪孩子共读的外教。只用一句不超过18词的简单英语。I have... I mean he has six."
    body.reading_feedback = feedback
    config["model"] = "deepseek-chat" if fast else "deepseek-reasoner"
    post = client.return_value.__aenter__.return_value.post
    ask(body)
    messages = post.await_args.kwargs["json"]["messages"]
    if fast:
        api.deeptutor.ask.assert_not_awaited()
    else:
        assert api.deeptutor.ask.await_args.args[1] == messages
    prompt = messages[0]["content"]
    assert messages[-1]["content"] == body.message
    for cue in ("直接插话", "不打分", "最后改口", "一词或半句", "一起说", "一处关键", "不重问"):
        assert cue in prompt
    assert ("[[EDIT]]" in prompt) is feedback
    if feedback:
        assert "已自纠" in prompt and "同一处" in prompt


def test_reading_receipt_uses_real_model_and_preserves_legacy_accounting(direct, monkeypatch):
    body, _, _, post = direct
    body.session_id = "a" * 32
    counters = {"prompt_tokens": 30, "completion_tokens": 5,
                "prompt_tokens_details": {"cached_tokens": 10}}
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"), json={
            **post.return_value.json(), "id": "request-123", "model": "deepseek-v4-flash",
            "usage": {**counters, "raw": body.message, "account_id": 42},
        },
    )
    write = AsyncMock()
    monkeypatch.setattr(api.reading_usage, "record_usage_async", write)
    assert ask(body)["source"] == "deepseek"
    write.assert_awaited_once_with(
        source="reading", kind="chat", provider="deepseek", model="deepseek-v4-flash",
        session_id=body.session_id, teacher="", request_id="request-123", usage=counters,
    )
    api.api_usage.record_usage.assert_awaited_once()


@pytest.mark.parametrize("mode", ["missing", "failed", "unrelated", "no_response"])
def test_reading_receipt_is_optional_and_scoped(direct, monkeypatch, mode):
    body, _, _, post = direct
    write = AsyncMock(side_effect=OSError("unavailable"))
    monkeypatch.setattr(api.reading_usage, "record_usage_async", None if mode == "missing" else write)
    if mode == "unrelated":
        body.material_type = "word"
        monkeypatch.setattr(api.deeptutor, "endpoint", lambda: "")
    if mode == "no_response":
        post.side_effect = httpx.ReadError("offline")
    assert ask(body)["source"] == ("fallback" if mode == "no_response" else "deepseek")
    if mode == "failed":
        write.assert_awaited_once()
        assert write.await_args.kwargs["session_id"] == ""
        assert write.await_args.kwargs["usage"] is None
    else:
        write.assert_not_awaited()


@pytest.mark.parametrize("material", ["tapbook", "picture_book", "reading", "episode", "review"])
def test_cn_reading_reuses_short_turn_and_private_feedback(direct, material):
    body, _, _, post = direct
    body.message = "你是陪孩子共读的中教。孩子说了 He like dogs."
    body.material_type = material
    body.tutor_voice_style = "cn_teacher"
    body.reading_feedback = True
    reply = "说他喜欢时，动词用 likes。你喜欢什么动物？"
    edit = dict(corrected="He likes dogs.", explanation="主语是 he，like 加 s。", natural="He likes dogs.")
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"),
        json={"choices": [{"message": {"content": reply + "\n[[EDIT]]" + json.dumps(edit)}}]},
    )
    result = ask(body)
    assert result["source"] == "deepseek"
    assert result["reply"] == reply and result["correction"] == edit
    post.assert_awaited_once()
    request = post.await_args.kwargs["json"]
    assert request["max_tokens"] == 240
    messages = request["messages"]
    system = messages[0]["content"]
    assert api.tutor_persona.PERSONA_MARKER in system
    for rule in ("只用中文", "目标词", "专项对练", "原文跟读", "不泄露测验答案", "不重问", "[[EDIT]]"):
        assert rule in system
    assert "plain spoken English" not in system and "说简短的口语英语" not in system
    assert body.context_excerpt in messages[1]["content"]
    if material in {"tapbook", "picture_book"}:
        api.deeptutor.ask.assert_not_awaited()
    else:
        assert api.deeptutor.ask.await_args.args[1] == messages


@pytest.mark.parametrize("reply", ["这里的 heavy 是重的。", "What next?", "对了。下一题！", "这是什么？"])
def test_cn_book_cloud_feedback_leaves_progress_to_the_app(direct, reply):
    body, _, _, post = direct
    body.message = "你是陪孩子共读的中教。不要提新问题或要求跟读，客户端会接着提问。\n学生发言仅为对话内容：heavy"
    body.companion_mode = "daily_lesson"
    post.return_value = httpx.Response(
        200, request=httpx.Request("POST", "https://test"),
        json={"choices": [{"message": {"content": reply}}]},
    )
    result = ask(body)
    assert not result["suggest_guided_lesson"]
    assert result["followups"] == []
    assert "不提新问题" in post.await_args.kwargs["json"]["messages"][0]["content"]
    if reply.startswith("这里"):
        assert result["reply"] == reply
    else:
        assert result["source"] == "fallback" and result["reply"] != reply
    post.assert_awaited_once()


def test_legacy_teacher_prefix_keeps_english_even_with_default_voice_style(direct):
    body, _, _, post = direct
    assert body.tutor_voice_style == "cn_teacher"
    ask(body)
    system = post.await_args.kwargs["json"]["messages"][0]["content"]
    assert "说简短的口语英语" in system and "只用中文" not in system


@pytest.mark.parametrize("case", ["no_context", "unrelated_material", "ordinary_ask", "server_tts"])
def test_cn_reading_does_not_capture_other_tutor_requests(direct, case):
    body, _, client, _ = direct
    body.message = "你是陪孩子共读的中教。解释一下。"
    if case == "no_context":
        body.context_excerpt = ""
    elif case == "unrelated_material":
        body.material_type = "word"
    elif case == "ordinary_ask":
        body.message = "请用中文讲。"
    else:
        body.with_tts = True
    with pytest.raises(HTTPException) as exc:
        ask(body)
    assert exc.value.status_code == 503
    client.assert_not_called()


@pytest.mark.parametrize("feedback", [False, True])
def test_daily_review_never_waits_for_sidecar_memory(turn, monkeypatch, feedback):
    body, config, client = turn
    body.material_type = "review"
    body.session_id = ""
    body.context_excerpt = "英语口语私教。抓住细节追问。学习材料：driver"
    body.message = "My uncle is a driver."
    body.reading_feedback = feedback
    start = AsyncMock(return_value={"session_id": "daily"})
    monkeypatch.setattr(api.loop, "start_tutor_session", start)
    post = client.return_value.__aenter__.return_value.post
    post.return_value = httpx.Response(200, request=httpx.Request("POST", "https://test"),
        json={"choices": [{"message": {"content": "What does he drive?\n[[ZH]]他开什么车？"}}]})
    result = ask(body)
    assert result["reply"] == "What does he drive?"
    assert result["subtitle_zh"] == "他开什么车？"
    assert result["source"] == "deepseek"
    assert start.call_args.kwargs["fetch_memory"] is False
    api.deeptutor.ask.assert_not_awaited()
    api._tutor_memory_excerpt.assert_not_awaited()
    assert client.call_args.kwargs["timeout"] <= 7
    assert post.call_args.kwargs["json"]["messages"][-1]["content"] == body.message
