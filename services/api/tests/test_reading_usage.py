"""Only completed reading provider calls reach the anonymous usage ledger."""

import asyncio
import json
import sqlite3
from unittest.mock import AsyncMock, MagicMock

import httpx
import pytest

from app.services import deeptutor, reading_aliyun, reading_companion, reading_usage


def _socket(events):
    connect = MagicMock()
    socket = connect.return_value.__aenter__.return_value
    socket.recv = AsyncMock(return_value=json.dumps({"header": {"event": "task-started"}}))
    socket.__aiter__.return_value = events
    return connect


@pytest.mark.parametrize("usage", [{"characters": 12}, None])
async def test_reply_tts_counts_once_with_and_without_vendor_units(monkeypatch, tmp_path, usage):
    write = AsyncMock()
    monkeypatch.setattr(reading_usage, "record_usage_async", write)
    events = [
        b"audio",
        json.dumps({"header": {"event": "result-generated"}, "payload": {"usage": usage}}),
        b"more audio",
        json.dumps({"header": {"event": "task-finished", "task_id": "tts-123"}}),
    ]
    monkeypatch.setattr("websockets.asyncio.client.connect", _socket(events))
    tts = reading_aliyun.QwenAudioTts("test-key")
    path = str(tmp_path / "reply.mp3")
    # Ordinary narration, pre-generation and other callers share this adapter.
    await tts.synthesize("Narration", path)
    write.assert_not_awaited()
    async with reading_usage.collect("a" * 32):
        await tts.synthesize("Teacher", path, voice="longanfengyue_v3.1")
    write.assert_awaited_once_with(
        source="reading", provider="dashscope", kind="tts", model="qwen-audio-3.1-tts-plus",
        request_id="tts-123", session_id="a" * 32, teacher="", usage=usage,
        unit="characters", units=12 if usage else 7, **({} if usage else {"measured": False}),
    )


async def test_sidecar_uses_only_terminal_usage_and_never_its_room(monkeypatch):
    write = AsyncMock()
    monkeypatch.setattr(reading_usage, "record_usage_async", write)
    usage = {"input_tokens": 19, "output_tokens": 3}
    events = [
        json.dumps({"type": "content", "content": "private", "session_id": "room-secret"}),
        json.dumps({"type": "done", "metadata": {
            "model": "example", "request_id": "sidecar-01", "usage": usage,
        }}),
    ]
    monkeypatch.setattr(deeptutor, "connect", _socket(events))
    async with reading_usage.collect("cmp_123456789abc"):
        result = await deeptutor.run_turn("ws://test", {})
    assert result.text == "private"
    write.assert_awaited_once_with(
        source="reading", provider="deeptutor", kind="chat", model="example", usage=usage,
        request_id="sidecar-01", session_id="cmp_123456789abc", teacher="",
    )


@pytest.mark.parametrize("call", [
    reading_companion._judge_via_deepseek,
    reading_companion._question_via_deepseek,
])
async def test_reading_companion_response_is_metered_before_content_parsing(call, monkeypatch):
    write = AsyncMock()
    monkeypatch.setattr(reading_usage, "record_usage_async", write)
    monkeypatch.setattr(reading_companion, "resolve_deepseek", lambda: {
        "base": "https://example.test", "key": "test-key", "model": "deepseek-chat",
    })
    usage = {"prompt_tokens": 41, "completion_tokens": 2}
    response = httpx.Response(200, request=httpx.Request("POST", "https://example.test"),
                              json={"id": "request-01", "usage": usage, "choices": [{"message": {}}]})
    monkeypatch.setattr(httpx.AsyncClient, "post", AsyncMock(return_value=response))
    async with reading_usage.collect("cmp_123456789abc"):
        assert await call("private") is None
    write.assert_awaited_once_with(
        source="reading", provider="deepseek", kind="chat", model="deepseek-chat",
        usage=usage, request_id="request-01", session_id="cmp_123456789abc", teacher="",
    )


async def test_concurrent_receipts_are_isolated_deduplicated_and_anonymous(monkeypatch, tmp_path):
    if reading_usage.record_usage_async is None:
        pytest.skip("standalone API without shared ledger")
    path = tmp_path / "usage.sqlite3"
    monkeypatch.setenv("AE_COACH_COST_DB", str(path))

    async def complete(sid, request, count):
        async with reading_usage.collect(sid):
            await asyncio.sleep(0)
            reading_usage.deepseek({
                "id": request, "model": "deepseek-v4-flash",
                "usage": {"prompt_tokens": count, "completion_tokens": 4,
                          "prompt_cache_hit_tokens": 2, "raw": "private"},
            }, "deepseek-chat")

    await asyncio.gather(
        complete("a" * 32, "request-1", 20), complete("b" * 32, "request-2", 30),
    )
    await complete("a" * 32, "request-1", 20)
    await complete("account@example.test", "request-3", 10)
    with sqlite3.connect(path) as db:
        rows = db.execute("SELECT * FROM calls ORDER BY input_tokens").fetchall()
        sessions = db.execute("SELECT session FROM calls ORDER BY input_tokens").fetchall()
    assert len(rows) == 3
    assert sessions[0][0] == ""
    assert sessions[1][0] and sessions[2][0] and sessions[1] != sessions[2]
    assert all(secret not in str(rows) for secret in (
        "a" * 32, "b" * 32, "request-", "account@example.test", "private",
    ))
