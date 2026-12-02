import os

os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///./test_vocab_yesno.db"
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app
from app.services import vocab_yesno as vy


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


async def _login(client: AsyncClient, phone: str) -> dict[str, str]:
    send = await client.post("/api/auth/sms/send", json={"phone": phone})
    assert send.status_code == 200
    code = send.json().get("debug_code") or "123456"
    login = await client.post(
        "/api/auth/sms/login",
        json={"phone": phone, "code": code},
    )
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def test_standard_and_quick_specs():
    assert vy.TEST_SPECS["standard"]["n_real"] == 50
    assert vy.TEST_SPECS["standard"]["n_pseudo"] == 25
    assert vy.TEST_SPECS["quick"]["n_real"] == 20
    assert vy.TEST_SPECS["quick"]["n_pseudo"] == 10


def test_score_corrects_false_alarms():
    items = []
    # 10 easy real words all known
    for i in range(10):
        items.append(
            {
                "word": f"real{i}",
                "is_real": True,
                "rank": 100 + i,
                "layer": "0-1000",
            }
        )
    # 10 rare unknown
    for i in range(10):
        items.append(
            {
                "word": f"rare{i}",
                "is_real": True,
                "rank": 15000 + i,
                "layer": "10001-20000",
            }
        )
    # 10 pseudos, 2 false alarms
    for i in range(10):
        items.append({"word": f"pseudo{i}", "is_real": False})

    answers = {f"real{i}": "yes" for i in range(10)}
    answers.update({f"rare{i}": "no" for i in range(10)})
    answers.update({f"pseudo{i}": ("yes" if i < 2 else "no") for i in range(10)})

    scored = vy.score_yesno(items=items, answers=answers)
    assert scored["pf"] == pytest.approx(0.2)
    assert scored["ph"] == pytest.approx(0.5)
    assert scored["estimate"] < 5000
    assert scored["reliability"] == "medium"
    assert scored["ci_low"] <= scored["estimate"] <= scored["ci_high"]
    assert "rare0" in scored["unknown_words"]
    assert "real0" in scored["known_words"]


def test_score_zero_when_all_guessing():
    items = [
        {"word": "a", "is_real": True, "rank": 50, "layer": "0-1000"},
        {"word": "b", "is_real": True, "rank": 1500, "layer": "1001-3000"},
        {"word": "p1", "is_real": False},
        {"word": "p2", "is_real": False},
    ]
    answers = {"a": "yes", "b": "yes", "p1": "yes", "p2": "yes"}
    scored = vy.score_yesno(items=items, answers=answers)
    assert scored["estimate"] == 0
    assert scored["p_true"] == 0
    assert scored["reliability"] == "low"


@pytest.mark.asyncio
async def test_start_submit_anonymous_and_logged_in():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        start = await client.post("/api/vocab-test/start", json={"test_type": "quick"})
        assert start.status_code == 200, start.text
        body = start.json()
        assert body["test_type"] == "quick"
        assert body["n_real"] == 20
        assert body["n_pseudo"] == 10
        assert len(body["items"]) == 30

        answers = {}
        for item in body["items"]:
            # Honest-ish: mark real yes only for first half of reals by order.
            answers[item["word"]] = "yes" if item["is_real"] else "no"

        # Need full items with layer/rank for scoring when session may be lost —
        # session should still be in-process for this test.
        submit = await client.post(
            "/api/vocab-test/submit",
            json={
                "test_id": body["test_id"],
                "test_type": "quick",
                "answers": answers,
            },
        )
        assert submit.status_code == 200, submit.text
        result = submit.json()
        assert "estimate" in result
        assert result["pf"] == 0
        assert result["ci_high"] >= result["estimate"]

        headers = await _login(client, "13900005501")
        start2 = await client.post(
            "/api/vocab-test/start",
            headers=headers,
            json={"test_type": "quick"},
        )
        assert start2.status_code == 200, start2.text
        body2 = start2.json()
        answers2 = {
            it["word"]: ("yes" if it["is_real"] else "no") for it in body2["items"]
        }
        submit2 = await client.post(
            "/api/vocab-test/submit",
            headers=headers,
            json={
                "test_id": body2["test_id"],
                "test_type": "quick",
                "answers": answers2,
            },
        )
        assert submit2.status_code == 200, submit2.text
        assert submit2.json()["queued_review"] >= 0

        hist = await client.get("/api/vocab-test/history", headers=headers)
        assert hist.status_code == 200
        assert len(hist.json()["items"]) >= 1

        # Cooldown: immediate second submit of new start should 429 after one save.
        start3 = await client.post(
            "/api/vocab-test/start",
            headers=headers,
            json={"test_type": "quick"},
        )
        assert start3.status_code == 429
