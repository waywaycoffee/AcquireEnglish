"""CAS document backups + sync status for cross-device restore."""
import os

os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///./test_device_sync_backups.db"
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

from app.database import Base, engine
from app.main import app


@pytest_asyncio.fixture(autouse=True)
async def clean():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


async def account(client: AsyncClient, phone: str):
    sent = await client.post("/api/auth/sms/send", json={"phone": phone})
    login = await client.post(
        "/api/auth/sms/login",
        json={"phone": phone, "code": sent.json()["debug_code"]},
    )
    assert login.status_code == 200, login.text
    return {"Authorization": "Bearer " + login.json()["access_token"]}


@pytest.mark.asyncio
async def test_reading_wordbook_settings_cas_and_privacy():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        a = await account(client, "13900002001")
        b = await account(client, "13900002002")

        for path in (
            "/api/reading-backup",
            "/api/wordbook-backup",
            "/api/app-settings-backup",
            "/api/sync/status",
        ):
            assert (await client.get(path)).status_code == 401

        empty = await client.get("/api/reading-backup", headers=a)
        assert empty.status_code == 200
        assert empty.json() == {"revision": 0, "state": None}

        reading_state = {
            "version": 1,
            "docs": [{"id": "d1", "title": "Hello", "plainText": "hi"}],
            "progress": {"d1": {"docId": "d1", "percent": 0.5}},
            "vocabLists": {"known": ["a"], "focus": ["b"]},
        }
        saved = await client.put(
            "/api/reading-backup",
            headers=a,
            json={"revision": 0, "state": reading_state},
        )
        assert saved.status_code == 200 and saved.json()["revision"] == 1
        assert (await client.put(
            "/api/reading-backup",
            headers=a,
            json={"revision": 0, "state": reading_state},
        )).status_code == 409
        assert (await client.get("/api/reading-backup", headers=b)).json()["state"] is None

        wordbook_state = {
            "version": 1,
            "entries": [{"word": "apple", "favorite": True, "occurrences": []}],
            "streak": {"count": 2},
        }
        wb = await client.put(
            "/api/wordbook-backup",
            headers=a,
            json={"revision": 0, "state": wordbook_state},
        )
        assert wb.status_code == 200 and wb.json()["revision"] == 1
        assert (await client.put(
            "/api/wordbook-backup",
            headers=a,
            json={"revision": 1, "state": {**wordbook_state, "streak": {"count": 3}}},
        )).json()["revision"] == 2
        assert (await client.put(
            "/api/wordbook-backup",
            headers=a,
            json={"revision": 1, "state": wordbook_state},
        )).status_code == 409

        settings_state = {
            "version": 1,
            "learningSettings": {"subtitleMode": "双语", "playbackSpeed": "0.8×"},
            "wordReviewPrefs": {"dailyNewLimit": 20},
            "examProfile": {"familyId": "ielts"},
            "writingDrafts": [{"id": "d", "body": "My story"}],
            "examErrorBook": [{"id": "e"}],
        }
        st = await client.put(
            "/api/app-settings-backup",
            headers=a,
            json={"revision": 0, "state": settings_state},
        )
        assert st.status_code == 200 and st.json()["revision"] == 1
        got = await client.get("/api/app-settings-backup", headers=a)
        assert got.json()["state"]["learningSettings"]["subtitleMode"] == "双语"
        assert got.json()["state"] == settings_state
        old = await client.put("/api/app-settings-backup", headers=a, json={
            "revision": 1, "state": {"version": 1, "learningSettings": {}},
        })
        assert old.json()["state"]["writingDrafts"] == settings_state["writingDrafts"]
        assert (await client.get("/api/app-settings-backup", headers=b)).json()["state"] is None
        cleared = await client.put("/api/app-settings-backup", headers=a, json={
            "revision": 2, "state": {"version": 1, "writingDrafts": []},
        })
        assert cleared.json()["state"]["writingDrafts"] == []


@pytest.mark.asyncio
async def test_sync_status_and_learning_modules_mounted():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        a = await account(client, "13900002003")
        status = await client.get("/api/sync/status", headers=a)
        assert status.status_code == 200
        body = status.json()
        assert body["review"] == 0
        assert body["reading"] == 0
        assert body["wordbook"] == 0
        assert body["appSettings"] == 0
        assert body["learningModules"]["ipa"] == 0

        await client.put(
            "/api/reading-backup",
            headers=a,
            json={
                "revision": 0,
                "state": {"version": 1, "docs": [], "progress": {}, "vocabLists": {}},
            },
        )
        await client.put(
            "/api/learning-modules/ipa/progress",
            headers=a,
            json={
                "revision": 0,
                "state": {"version": 1, "lesson": 1, "line": 0, "completed": [0]},
            },
        )
        status2 = (await client.get("/api/sync/status", headers=a)).json()
        assert status2["reading"] == 1
        assert status2["learningModules"]["ipa"] == 1
        assert status2["learningModules"]["phonics"] == 0


@pytest.mark.asyncio
async def test_forest_two_devices_offline_replay_and_isolation():
    path = "/api/forest-backup"
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        a = await account(client, "13900002051")
        b = await account(client, "13900002052")
        assert (await client.get(path)).status_code == 401

        async def put(device, seq, rev, local, base=None):
            return await client.put(path, headers=a, json={"revision": rev, "state": {
                "version": 1, "client": device * 32, "sequence": seq,
                "local": local, "base": base,
            }})

        first = {"candy": 40, "stageStars": {"1": 2}, "items": {"shieldCharm": 1},
                 "wordCards": [{"lemma": "cat", "count": 1, "gloss": "猫"}]}
        assert (await put("a", 1, 0, first)).status_code == 200
        base = (await client.get(path, headers=a)).json()["state"]
        assert base["candy"] == 40
        assert (await client.get(path, headers=b)).json()["state"] is None
        left = dict(base, candy=20, marbles=1, stageStars={"1": 3}, items={})
        assert (await put("a", 2, 1, left, base)).status_code == 200
        right = dict(base, candy=45, unlockedPets=["hamster", "gecko"],
                     equippedPetId="gecko", clearedStageIds=["1", "2"])
        assert (await put("b", 1, 1, right, base)).status_code == 409
        saved = (await put("b", 1, 2, right, base)).json()
        assert saved["revision"] == 3
        state = saved["state"]
        assert state["candy"] == 25 and state["marbles"] == 1
        assert state["stageStars"]["1"] == 3 and state["equippedPetId"] == "gecko"
        assert state["items"]["shieldCharm"] == 0 and state["wordCards"][0]["count"] == 1
        assert (await put("a", 2, 1, left, base)).json() == saved
        conflict = await put("c", 1, 3, dict(base, candy=0), base)
        assert conflict.status_code == 409 and conflict.json()["detail"] == "forest_balance_conflict"
        assert (await client.get(path, headers=a)).json() == saved
        assert (await put("c", 1, 3, {"candy": -5})).status_code == 422
        summary = await client.get(path + "/summary", headers=a)
        assert summary.headers["cache-control"] == "no-store"
        assert summary.json()["state"] == dict(pets=2, stages=2, stars=3, candy=25, shards=0, cards=1)
        assert (await client.get(path + "/summary", headers=b)).json()["state"] is None


def test_endless_record_merges_by_day_then_score():
    from app.routers.forest_backup import Change, Save, merge

    day = "2026-12-16"
    cloud = Save(endlessDay=day, endlessBest=14)
    for local, expected in [
        (Save(), 14),
        (Save(endlessDay=day, endlessBest=9), 14),
        (Save(endlessDay=day, endlessBest=16), 16),
        (Save(endlessDay="2026-12-17", endlessBest=1), 1),
        (Save(endlessDay="2026-12-15", endlessBest=42), 14),
    ]:
        result = merge(cloud, Change(version=1, client="a" * 32, sequence=1,
                                     base=None, local=local))
        assert result.endlessBest == expected
        assert result.endlessDay == max(day, local.endlessDay)
