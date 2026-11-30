"""HTTP routes for extended DeepTutor tutor capabilities."""

from __future__ import annotations

import atexit
import json
import os
import tempfile
import uuid
from pathlib import Path

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient
from websockets.asyncio.server import serve

_TEST_DB = (
    Path(tempfile.gettempdir())
    / f"test_deeptutor_routes_{os.getpid()}_{uuid.uuid4().hex}.db"
)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TEST_DB.as_posix()}"
os.environ["AUTH_SMS_MOCK"] = "true"


def _cleanup_test_db() -> None:
    for suffix in ("", "-wal", "-shm", "-journal"):
        path = Path(str(_TEST_DB) + suffix)
        try:
            path.unlink(missing_ok=True)
        except OSError:
            pass


atexit.register(_cleanup_test_db)

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app
from app.services import deeptutor


async def _reset_sqlite_schema() -> None:
    await engine.dispose()
    _cleanup_test_db()
    async with engine.begin() as conn:
        await conn.run_sync(lambda c: Base.metadata.create_all(c, checkfirst=True))


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    await _reset_sqlite_schema()
    yield
    await engine.dispose()


async def _sms_token(client: AsyncClient, phone: str = "13900006660") -> str:
    send = await client.post("/api/auth/sms/send", json={"phone": phone})
    assert send.status_code == 200, send.text
    code = send.json().get("debug_code") or "123456"
    login = await client.post(
        "/api/auth/sms/login",
        json={"phone": phone, "code": code},
    )
    assert login.status_code == 200, login.text
    return login.json()["access_token"]


@pytest.mark.asyncio
async def test_mastery_path_route_requires_deeptutor(monkeypatch):
    monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", "")
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900006661")
        headers = {"Authorization": f"Bearer {token}"}
        res = await client.post(
            "/api/learn-loop/tutor/mastery-path",
            headers=headers,
            json={"vocab_sample": ["hello", "world"]},
        )
        assert res.status_code == 503


@pytest.mark.asyncio
async def test_mastery_path_route_mocked(monkeypatch):
    async def engine(socket):
        request = json.loads(await socket.recv())
        assert request["capability"] == "mastery_path"
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        {
                            "title": "Mock path",
                            "summary": "two stages",
                            "stages": [
                                {
                                    "name": "S1",
                                    "days": 3,
                                    "focus_words": ["hello"],
                                    "tasks": ["quiz"],
                                }
                            ],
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
        monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", url)
        transport = ASGITransport(app=fastapi_app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            token = await _sms_token(client, phone="13900006662")
            headers = {"Authorization": f"Bearer {token}"}
            res = await client.post(
                "/api/learn-loop/tutor/mastery-path",
                headers=headers,
                json={"vocab_sample": ["hello", "world"]},
            )
            assert res.status_code == 200, res.text
            body = res.json()
            assert body["source"] == "deeptutor"
            assert body["path"]["title"] == "Mock path"


@pytest.mark.asyncio
async def test_oral_practice_route_mocked(monkeypatch):
    async def engine(socket):
        await socket.recv()
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        {
                            "sentence": "Practice makes perfect.",
                            "hint_zh": "清晰咬字",
                            "focus_words": ["practice"],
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
        monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", url)
        transport = ASGITransport(app=fastapi_app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            token = await _sms_token(client, phone="13900006663")
            headers = {"Authorization": f"Bearer {token}"}
            res = await client.post(
                "/api/learn-loop/tutor/oral-practice",
                headers=headers,
                json={"words": ["practice"], "theme": "motivation"},
            )
            assert res.status_code == 200, res.text
            assert res.json()["practice"]["sentence"].startswith("Practice")


@pytest.mark.asyncio
async def test_quiz_generate_words_only_mocked(monkeypatch):
    async def engine(socket):
        await socket.recv()
        await socket.send(
            json.dumps(
                {
                    "type": "content",
                    "content": json.dumps(
                        [{"stem": "Define hello", "answer": "greeting"}],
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
        monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", url)
        transport = ASGITransport(app=fastapi_app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            token = await _sms_token(client, phone="13900006664")
            headers = {"Authorization": f"Bearer {token}"}
            res = await client.post(
                "/api/learn-loop/tutor/quiz/generate",
                headers=headers,
                json={"words": ["hello", "world"], "count": 1},
            )
            assert res.status_code == 200, res.text
            assert res.json()["count"] >= 1