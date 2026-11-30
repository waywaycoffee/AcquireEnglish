"""DeepTutor Top3: memory wiring, audio-overview URL, meaningful_listen."""

from __future__ import annotations

import json
from unittest.mock import AsyncMock

import pytest
from websockets.asyncio.server import serve

from app.services import deeptutor
from app.services import learn_loop as loop
from app.services.tutor_audio_overview import attach_overview_audio


def test_memory_on_start_turn_payload(monkeypatch):
    monkeypatch.setattr(
        deeptutor.settings, "deeptutor_ws_url", "ws://127.0.0.1:9/ws"
    )
    payload = deeptutor.build_start_turn_payload(
        capability="chat",
        content="hi",
        memory_excerpt="- prior ask note",
        tools=deeptutor.kb_tools(),
    )
    assert "kb" in payload["tools"]
    assert payload["config"]["acquire_english_memory_excerpt"].startswith("- prior")


@pytest.mark.asyncio
async def test_audio_overview_attach_without_key(monkeypatch):
    from app.config import settings

    monkeypatch.setattr(settings, "dashscope_api_key", "")
    parsed = await attach_overview_audio(
        user_id=1,
        material_id="ep1",
        parsed={"outline": "Hello world overview text here."},
    )
    assert parsed.get("tts_error") == "no_dashscope"
    assert parsed.get("audio_url", "") == ""


@pytest.mark.asyncio
async def test_audio_overview_route_mocked_tts(monkeypatch):
    import atexit
    import os
    import tempfile
    import uuid
    from pathlib import Path

    from httpx import ASGITransport, AsyncClient

    _TEST_DB = (
        Path(tempfile.gettempdir())
        / f"test_audio_ov_{os.getpid()}_{uuid.uuid4().hex}.db"
    )
    os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TEST_DB.as_posix()}"
    os.environ["AUTH_SMS_MOCK"] = "true"

    def _cleanup() -> None:
        for suffix in ("", "-wal", "-shm", "-journal"):
            try:
                Path(str(_TEST_DB) + suffix).unlink(missing_ok=True)
            except OSError:
                pass

    atexit.register(_cleanup)

    import app.models  # noqa: F401
    from app.database import Base, engine
    from app.main import app as fastapi_app

    async with engine.begin() as conn:
        await conn.run_sync(lambda c: Base.metadata.create_all(c, checkfirst=True))

    async def engine_ws(socket):
        await socket.recv()
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        {
                            "outline": "Summary line for TTS.",
                            "sections": [],
                        },
                        ensure_ascii=False,
                    ),
                }
            )
        )
        await socket.send(
            json.dumps({"type": "done", "metadata": {"status": "completed"}})
        )

    async with serve(engine_ws, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        url = f"ws://127.0.0.1:{port}/ws"
        monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", url)

        async def fake_attach(**_kwargs):
            return {"outline": "Summary line.", "audio_url": "https://cdn/x.mp3"}

        monkeypatch.setattr(
            "app.routers.learn_loop.attach_overview_audio",
            AsyncMock(side_effect=fake_attach),
        )

        transport = ASGITransport(app=fastapi_app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            send = await client.post("/api/auth/sms/send", json={"phone": "13900007701"})
            code = send.json().get("debug_code") or "123456"
            login = await client.post(
                "/api/auth/sms/login",
                json={"phone": "13900007701", "code": code},
            )
            token = login.json()["access_token"]
            res = await client.post(
                "/api/learn-loop/tutor/audio-overview",
                headers={"Authorization": f"Bearer {token}"},
                json={"passage": "Long passage " * 10, "material_id": "read_1"},
            )
            assert res.status_code == 200, res.text
            body = res.json()
            assert body["audio_url"] == "https://cdn/x.mp3"

    await engine.dispose()
    _cleanup()