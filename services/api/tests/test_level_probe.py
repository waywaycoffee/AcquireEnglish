"""Level probe rubric + finish → user_levels (no live DeepTutor)."""

from __future__ import annotations

import json
import os
import tempfile
import uuid
from pathlib import Path

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient
from sqlalchemy import select

_TEST_DB = (
    Path(tempfile.gettempdir())
    / f"test_level_probe_{os.getpid()}_{uuid.uuid4().hex}.db"
)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TEST_DB.as_posix()}"
os.environ["AUTH_SMS_MOCK"] = "true"

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app
from app.models import TutorSessionRow, UserLevelRow
from app.services import level_probe as probe_svc
from app.services import learn_loop as loop
from app.services.level_probe import load_rubric, parse_finish_scores_payload


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    await engine.dispose()
    for suffix in ("", "-wal", "-shm", "-journal"):
        try:
            Path(str(_TEST_DB) + suffix).unlink(missing_ok=True)
        except OSError:
            pass
    async with engine.begin() as conn:
        await conn.run_sync(lambda c: Base.metadata.create_all(c, checkfirst=True))
    yield
    await engine.dispose()


async def _sms_token(client: AsyncClient, phone: str = "13900004444") -> str:
    send = await client.post("/api/auth/sms/send", json={"phone": phone})
    assert send.status_code == 200, send.text
    code = send.json().get("debug_code") or "123456"
    login = await client.post(
        "/api/auth/sms/login",
        json={"phone": phone, "code": code},
    )
    assert login.status_code == 200, login.text
    return login.json()["access_token"]


def test_rubric_load_and_parse_finish():
    rubric = load_rubric()
    assert rubric["version"] == "level_rubric_v1"
    dims = rubric.get("dimensions") or []
    assert "listening" in dims
    assert "writing" in dims
    payload = json.dumps(
        {
            "observed_scores": [
                {"dimension": "vocab", "score": 62, "confidence": 0.6},
                {"dimension": "listening", "score": 55},
                {"dimension": "reading", "score": 70},
                {"dimension": "grammar", "score": 66},
            ]
        },
        ensure_ascii=False,
    )
    rows = parse_finish_scores_payload(payload)
    assert len(rows) == 4
    assert {r["dimension"] for r in rows} == {
        "vocab",
        "listening",
        "reading",
        "grammar",
    }


@pytest.mark.asyncio
async def test_finish_probe_ingests_listening_writing():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client)
        headers = {"Authorization": f"Bearer {token}"}

        from app.database import SessionLocal

        sid = ""
        user_id = 0
        async with SessionLocal() as db:
            from app.models import User

            user = (
                await db.execute(select(User).limit(1))
            ).scalar_one()
            user_id = int(user.id)
            session = await loop.start_tutor_session(
                db,
                user_id=user_id,
                material_id="level_probe",
                intent="level_probe",
                meta={
                    "probe": True,
                    "rubric_version": "level_rubric_v1",
                    "partial_scores": {"listening": 58, "writing": 52},
                },
            )
            sid = session["session_id"]

        finish = await client.post(
            "/api/learn-loop/assessment/finish",
            headers=headers,
            json={
                "session_id": sid,
                "observed_scores": [
                    {"dimension": "vocab", "score": 60},
                    {"dimension": "listening", "score": 58},
                    {"dimension": "reading", "score": 65},
                    {"dimension": "writing", "score": 52},
                    {"dimension": "grammar", "score": 61},
                    {"dimension": "speaking", "score": 50},
                ],
            },
        )
        assert finish.status_code == 200, finish.text
        body = finish.json()
        assert body["levels"]["viz_allowed"] is False
        assert len(body["ingested"]) == 6

        async with SessionLocal() as db:
            rows = (
                await db.execute(
                    select(UserLevelRow).where(UserLevelRow.user_id == user_id)
                )
            ).scalars().all()
            by_dim = {r.dimension: r for r in rows}
            assert by_dim["listening"].sample_count >= 1
            assert by_dim["writing"].sample_count >= 1


@pytest.mark.asyncio
async def test_assessment_start_503_without_deeptutor(monkeypatch):
    from app.services import deeptutor

    monkeypatch.setattr(deeptutor.settings, "deeptutor_ws_url", "")
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        token = await _sms_token(client, phone="13900005555")
        headers = {"Authorization": f"Bearer {token}"}
        start = await client.post(
            "/api/learn-loop/assessment/start",
            headers=headers,
            json={},
        )
        assert start.status_code == 503