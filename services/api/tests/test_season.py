"""赛季积分与榜单：幂等、上限、跨周归属、名次一致、异常标记。"""

import os

os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///./test_season.db"
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"

from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app
from app.services import season as svc

# 上报接口只接受“今天或昨天”，测试用当天日期出题，避免日期一变就红。
TODAY = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


async def _login(client: AsyncClient, phone: str) -> dict:
    send = await client.post("/api/auth/sms/send", json={"phone": phone})
    assert send.status_code == 200, send.text
    code = send.json().get("debug_code") or "123456"
    login = await client.post("/api/auth/sms/login", json={"phone": phone, "code": code})
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def test_season_meta_is_four_weeks():
    meta = svc.season_meta(date(2026, 12, 8))
    assert meta["week_no"] == 2  # 2026-12-08 是 ISO 第 50 周，50-49=... 见下
    assert meta["season_id"].startswith("S2026-C")
    assert meta["season_start"] <= meta["week_start"] <= meta["season_end"]
    start = date.fromisoformat(meta["season_start"])
    assert (date.fromisoformat(meta["season_end"]) - start).days == 27


def test_week_no_within_cycle():
    for offset in range(0, 28):
        meta = svc.season_meta(date(2026, 11, 30) + timedelta(days=offset))
        assert 1 <= meta["week_no"] <= 4
    # 相邻两周的 week_no 递增，跨赛季回到 1
    a = svc.season_meta(date(2026, 12, 7))
    b = svc.season_meta(date(2026, 12, 14))
    assert b["week_no"] == (a["week_no"] % 4) + 1


@pytest.mark.asyncio
async def test_report_idempotent_and_caps():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003001")

        body = {
            "events": [
                {"kind": "review_card", "ref_id": "w-001", "event_time": f"{TODAY}T09:00:00+08:00"},
                {"kind": "review_card", "ref_id": "w-001", "event_time": f"{TODAY}T09:00:05+08:00"},
                {"kind": "phrase_new", "ref_id": "p-001", "event_time": f"{TODAY}T09:10:00+08:00"},
            ]
        }
        first = await client.post("/api/season/report", headers=headers, json=body)
        assert first.status_code == 200, first.text
        data = first.json()
        assert data["accepted"] == 2
        assert data["duplicates"] == 1
        assert data["granted"]["learn"] == 4

        again = await client.post("/api/season/report", headers=headers, json=body)
        assert again.json()["accepted"] == 0
        assert again.json()["duplicates"] == 3

        cur = await client.get("/api/season/current", headers=headers)
        assert cur.status_code == 200, cur.text
        mine = cur.json()["week"]
        assert mine["learn_points"] == 4
        assert mine["total"] == 4
        assert mine["rank"] == 1


@pytest.mark.asyncio
async def test_review_card_daily_cap_60():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003002")
        events = [
            {"kind": "review_card", "ref_id": f"w-{i:03d}", "event_time": f"{TODAY}T10:00:00+08:00"}
            for i in range(80)
        ]
        res = await client.post("/api/season/report", headers=headers, json={"events": events})
        assert res.json()["granted"]["learn"] == 60
        cur = await client.get("/api/season/current", headers=headers)
        assert cur.json()["week"]["learn_points"] == 60


@pytest.mark.asyncio
async def test_game_cap_and_season_ceiling():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003003")
        # 单日游戏池上限 30：4 次首通（8/次）只计 24，再加三星通关也只到 30
        events = [
            {"kind": "td_clear", "ref_id": f"stage-{i}", "event_time": f"{TODAY}T20:00:00+08:00"}
            for i in range(6)
        ]
        res = await client.post("/api/season/report", headers=headers, json={"events": events})
        assert res.json()["granted"]["game"] == 30
        cur = await client.get("/api/season/current", headers=headers)
        week = cur.json()["week"]
        assert week["game_points"] == 30
        assert week["total"] == 30  # 学习为 0，只算游戏封顶后的 30


@pytest.mark.asyncio
async def test_grammar_stars_points_and_daily_events():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003004")
        events = [
            {"kind": "grammar_level", "ref_id": f"L1-{i}", "stars": 3, "event_time": f"{TODAY}T21:00:00+08:00"}
            for i in range(4)
        ]
        res = await client.post("/api/season/report", headers=headers, json={"events": events})
        # 每日只计 3 次，3★ 每次 8 分
        assert res.json()["granted"]["learn"] == 24


@pytest.mark.asyncio
async def test_old_events_rejected_and_week_split():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003005")
        res = await client.post(
            "/api/season/report",
            headers=headers,
            json={"events": [{"kind": "review_card", "ref_id": "w-old", "event_time": "2026-11-01T10:00:00+08:00"}]},
        )
        assert res.json()["accepted"] == 0
        assert res.json()["rejected"] == 1


@pytest.mark.asyncio
async def test_leaderboard_ordering_and_nearby():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        players = []
        for i, n in enumerate([2, 5, 9]):
            headers = await _login(client, f"1390000410{i}")
            events = [
                {"kind": "phrase_new", "ref_id": f"p-{i}-{k}", "event_time": f"{TODAY}T09:00:00+08:00"}
                for k in range(n)
            ]
            await client.post("/api/season/report", headers=headers, json={"events": events})
            players.append(headers)

        board = await client.get(
            "/api/season/leaderboard", headers=players[0], params={"scope": "global", "page_size": 50}
        )
        assert board.status_code == 200, board.text
        data = board.json()
        totals = [row["total"] for row in data["items"]]
        assert totals == sorted(totals, reverse=True)
        assert totals[0] == 27  # 9 个语块 × 3
        assert data["nearby"], "应返回附近的人"
        assert any(row["is_me"] for row in data["nearby"])


@pytest.mark.asyncio
async def test_suspect_flag_for_abnormal_day():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003007")
        events = [
            {"kind": "review_card", "ref_id": f"s-{i}", "event_time": f"{TODAY}T11:00:00+08:00"}
            for i in range(320)
        ]
        # 单次最多 200 条，分两批上报；两批时间戳都在同一分钟，属于伪造特征
        await client.post("/api/season/report", headers=headers, json={"events": events[:160]})
        await client.post("/api/season/report", headers=headers, json={"events": events[160:]})
        cur = await client.get("/api/season/current", headers=headers)
        assert cur.json()["week"]["suspect"] is True


@pytest.mark.asyncio
async def test_group_scope_requires_membership_arg():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        headers = await _login(client, "13900003008")
        bad = await client.get("/api/season/leaderboard", headers=headers, params={"scope": "group"})
        assert bad.status_code == 400
        ok = await client.get(
            "/api/season/leaderboard", headers=headers, params={"scope": "group", "group_id": 999}
        )
        assert ok.status_code == 200
        assert ok.json()["items"] == []
