import asyncio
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


@pytest.mark.parametrize("error", [asyncio.TimeoutError(), api.deeptutor.DeepTutorUnavailable("offline")])
def test_retry_keeps_context(turn, error):
    body, _, client = turn
    api.deeptutor.ask.side_effect = error
    assert ask(body)["source"] == "deepseek"
    post = client.return_value.__aenter__.return_value.post
    post.assert_awaited_once()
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
