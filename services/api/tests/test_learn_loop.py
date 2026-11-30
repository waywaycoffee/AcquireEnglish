"""Learn-loop + guided-lesson quota wiring (PRD M2–M4)."""

from __future__ import annotations

import atexit
import os
import tempfile
import uuid
from pathlib import Path

# Force (do not setdefault): services/api/.env also defines DATABASE_URL.
# Temp + pid + uuid avoids parallel agents/pytest stomping a shared file.
_TEST_DB = (
    Path(tempfile.gettempdir())
    / f"test_learn_loop_{os.getpid()}_{uuid.uuid4().hex}.db"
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

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app


async def _reset_sqlite_schema() -> None:
    """Recreate schema without drop_all.

    File-backed SQLite + MetaData.drop_all races when the DB file was deleted
    out-of-band (missing tables mid-FK order → OperationalError), leaving the
    next create_all / request on a half-built schema.
    """
    await engine.dispose()
    _cleanup_test_db()
    async with engine.begin() as conn:
        await conn.run_sync(lambda c: Base.metadata.create_all(c, checkfirst=True))


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    await _reset_sqlite_schema()
    yield
    await engine.dispose()


async def _sms_token(client: AsyncClient, phone: str = "13900002222") -> str:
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
async def test_goal_levels_and_events():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client)
        headers = {"Authorization": f"Bearer {token}"}

        catalog = await client.get("/api/learn-loop/goals/catalog", headers=headers)
        assert catalog.status_code == 200
        assert any(i["code"] == "cet4" for i in catalog.json()["items"])

        put = await client.put(
            "/api/learn-loop/goals/me",
            headers=headers,
            json={"goal_code": "cet4", "confirmed": True},
        )
        assert put.status_code == 200
        assert put.json()["goal_code"] == "cet4"

        ev = await client.post(
            "/api/learn-loop/events",
            headers=headers,
            json={
                "module": "dh",
                "event_type": "dh_read_score",
                "payload": {"score": 88, "material_id": "it_turns_out"},
            },
        )
        assert ev.status_code == 200
        assert ev.json()["deduped"] is False

        levels = await client.get("/api/learn-loop/levels", headers=headers)
        assert levels.status_code == 200
        body = levels.json()
        assert body["viz_allowed"] is False
        dims = {d["dimension"] for d in body["dimensions"]}
        assert dims >= {
            "vocab",
            "listening",
            "reading",
            "speaking",
            "writing",
            "grammar",
        }
        speaking = next(d for d in body["dimensions"] if d["dimension"] == "speaking")
        assert speaking["sample_count"] >= 1

        listen_ev = await client.post(
            "/api/learn-loop/events",
            headers=headers,
            json={
                "module": "player",
                "event_type": "meaningful_listen",
                "payload": {
                    "material_id": "ep_demo",
                    "completion_ratio": 0.8,
                },
                "event_id": "meaningful_listen_ep_demo",
            },
        )
        assert listen_ev.status_code == 200
        levels2 = await client.get("/api/learn-loop/levels", headers=headers)
        listening = next(
            d for d in levels2.json()["dimensions"] if d["dimension"] == "listening"
        )
        assert listening["sample_count"] >= 1

        today = await client.get("/api/learn-loop/today", headers=headers)
        assert today.status_code == 200


@pytest.mark.asyncio
async def test_guided_start_consumes_quota_and_degrades():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900003333")
        headers = {"Authorization": f"Bearer {token}"}
        start = await client.post(
            "/api/digital-human/sessions/start",
            headers=headers,
            json={
                "material_type": "chunk",
                "material_id": "it_turns_out",
                "mode": "simplex",
            },
        )
        assert start.status_code == 200, start.text
        data = start.json()
        assert data["session"]["session_id"]
        assert data.get("playback_mode") in {
            "pregen",
            "realtime",
            "audio",
            "degraded",
        }
        assert "quota" in data

        # Reading generic fallback by type
        reading = await client.post(
            "/api/digital-human/sessions/start",
            headers=headers,
            json={
                "material_type": "reading",
                "material_id": "doc_any_123",
                "mode": "simplex",
            },
        )
        assert reading.status_code == 200, reading.text
        assert reading.json()["script"]["script_id"] == "reading_generic_v1"


@pytest.mark.asyncio
async def test_reading_generic_resolve_unit():
    from app.services import digital_human_scripts as dh

    script = dh.resolve_script(material_type="reading", material_id="book_xyz")
    assert script is not None
    assert script["script_id"] == "reading_generic_v1"
    assert script["material_id"] == "book_xyz"
    media = dh.resolve_playback_media(script)
    assert media["playback_mode"] in {"pregen", "realtime", "audio", "degraded"}


@pytest.mark.asyncio
async def test_tutor_ask_and_complete_node_loop():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900004444")
        headers = {"Authorization": f"Bearer {token}"}

        ask = await client.post(
            "/api/learn-loop/tutor/ask",
            headers=headers,
            json={
                "message": "it turns out 和 turn out 有什么区别？",
                "material_id": "it_turns_out",
                "material_type": "chunk",
            },
        )
        assert ask.status_code == 200, ask.text
        body = ask.json()
        assert body.get("reply")
        assert body.get("session_id")
        assert body.get("source") in {"deepseek", "fallback"}

        start = await client.post(
            "/api/digital-human/sessions/start",
            headers=headers,
            json={
                "material_type": "chunk",
                "material_id": "it_turns_out",
                "mode": "simplex",
            },
        )
        assert start.status_code == 200, start.text
        session_id = start.json()["session"]["session_id"]
        script = start.json()["script"]
        node_id = script["segments"][0]["node_id"]

        done = await client.post(
            f"/api/digital-human/sessions/{session_id}/complete-node",
            headers=headers,
            json={"node_id": node_id, "score": 86, "is_passed": True},
        )
        assert done.status_code == 200, done.text

        today = await client.get("/api/learn-loop/today", headers=headers)
        assert today.status_code == 200
        assert today.json()["tutor_done"] is True


@pytest.mark.asyncio
async def test_curriculum_start_and_event():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900005555")
        headers = {"Authorization": f"Bearer {token}"}

        start = await client.post(
            "/api/learn-loop/tutor/curriculum/start?reset=true",
            headers=headers,
        )
        assert start.status_code == 200, start.text
        body = start.json()
        assert body["state"] == "level_test"
        assert "ui_title" in body
        assert "test_done" in (body.get("allowed_events") or [])

        bad = await client.post(
            "/api/learn-loop/tutor/curriculum/event",
            headers=headers,
            json={"event": "shadow_done"},
        )
        assert bad.status_code == 400

        ok = await client.post(
            "/api/learn-loop/tutor/curriculum/event",
            headers=headers,
            json={"event": "test_done"},
        )
        assert ok.status_code == 200, ok.text
        assert ok.json()["state"] == "reading"

        abort = await client.post(
            "/api/learn-loop/tutor/curriculum/abort",
            headers=headers,
        )
        assert abort.status_code == 200
        assert "cancelled" in abort.json()
