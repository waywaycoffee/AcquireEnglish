"""Private product feedback — user submit, admin list, not community."""

from __future__ import annotations

import os

os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///./test_product_feedback.db"
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"
os.environ.setdefault("PRODUCTION_MODE", "false")

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401
from app.database import Base, engine
from app.main import app as fastapi_app


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


@pytest.mark.asyncio
async def test_feedback_requires_auth():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        res = await client.post("/api/feedback", json={"body": "hello world"})
    assert res.status_code in (401, 403)


@pytest.mark.asyncio
async def test_private_feedback_submit_and_hide_from_community():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        send = await client.post("/api/auth/sms/send", json={"phone": "13900008888"})
        assert send.status_code == 200
        code = send.json().get("debug_code") or "123456"
        login = await client.post(
            "/api/auth/sms/login",
            json={"phone": "13900008888", "code": code},
        )
        assert login.status_code == 200, login.text
        token = login.json()["access_token"]
        headers = {"Authorization": f"Bearer {token}"}

        bad = await client.post(
            "/api/community/posts",
            headers=headers,
            json={"kind": "feedback", "title": "x", "body": "public complain"},
        )
        assert bad.status_code == 400

        ok = await client.post(
            "/api/feedback",
            headers=headers,
            json={
                "body": "冷启动试用：希望首页继续学习更明显",
                "category": "ux",
                "title": "试用反馈",
            },
        )
        assert ok.status_code == 200, ok.text
        assert ok.json().get("ok") is True
        assert ok.json().get("id")

        feed = await client.get("/api/community/feed", headers=headers)
        assert feed.status_code == 200
        kinds = {row.get("kind") for row in (feed.json() or [])}
        assert "feedback" not in kinds


@pytest.mark.asyncio
async def test_diagnostic_access_consent_and_retention(monkeypatch):
    from app.routers import diagnostics as diag
    from app.deps_admin import require_admin_token
    from app.database import SessionLocal
    from sqlalchemy import select
    from app.models import User

    async with AsyncClient(
        transport=ASGITransport(app=fastapi_app), base_url="http://test"
    ) as client:

        async def login(phone):
            sms = await client.post("/api/auth/sms/send", json={"phone": phone})
            auth = await client.post(
                "/api/auth/sms/login",
                json={"phone": phone, "code": sms.json().get("debug_code") or "123456"},
            )
            return {"Authorization": "Bearer " + auth.json()["access_token"]}

        h = await login("13900008889")
        async with SessionLocal() as db:
            uid = await db.scalar(select(User.id))
        other = await login("13900008890")
        path = "/api/diagnostics"
        admin = "/api/admin/diagnostics"
        report = dict(
            version="0.2.1+23",
            kind="remote",
            events=[
                dict(
                    at=123,
                    kind="http",
                    area="speech",
                    code=503,
                    stack=["lib/foo.dart:1:2", "virt 0000ab32"],event_id="a"*32,sdk_frames=["sdk.dart:2:1"],sdk_depth=4,
                )
            ],
        )
        assert (await client.get(admin, headers=h)).status_code in (401, 403, 503)
        assert (await client.post(path, json=report, headers=h)).status_code == 403
        assert (
            await client.post(path, json=dict(report, token="secret"), headers=h)
        ).status_code == 422
        fb = (
            await client.post("/api/feedback", json={"body": "bug"}, headers=h)
        ).json()["id"]
        attachment = dict(report, kind="feedback", feedback=fb)
        assert (
            await client.post(path, json=attachment, headers=other)
        ).status_code == 404
        assert (await client.post(path, json=attachment, headers=h)).status_code == 200
        fastapi_app.dependency_overrides[require_admin_token] = lambda: True
        try:
            assert (await client.post(f"{admin}/invite/{uid}")).status_code == 200
            assert (await client.post(path, json=report, headers=h)).status_code == 403
            assert (await client.post(path + "/session/accept", headers=h)).json()[
                "state"
            ] == "active"
            rid = (await client.post(path, json=report, headers=h)).json()["id"]
            assert (await client.get(f"{admin}/{rid}")).json()["events"][0][
                "code"
            ] == 503
            assert len((await client.get(admin)).json()["groups"]) == 2
            assert (
                len((await client.get(admin, params={"feedback": fb})).json()["rows"])
                == 1
            )
            for _ in range(2):
                assert (
                    await client.post(path, json=dict(report, kind="http"), headers=h)
                ).status_code == 200
            groups = (
                await client.get(admin, params={"version": report["version"]})
            ).json()["groups"]
            assert any(g["hits"] == 2 and g["users"] == 1 for g in groups)
            import httpx

            async def mock_analysis(self, url, **kwargs):
                payload = kwargs["json"]["messages"][-1]["content"]
                assert (
                    "trace" not in payload
                    and '"at"' not in payload
                    and "foo.dart" in payload and "sdk.dart" in payload and "a"*32 not in payload
                )
                return httpx.Response(
                    200,
                    request=httpx.Request("POST", url),
                    json={"choices": [{"message": {"content": "模拟分析"}}]},
                )

            with monkeypatch.context() as patch:
                patch.setattr(diag.settings, "dashscope_api_key", "test")
                patch.setattr(httpx.AsyncClient, "post", mock_analysis)
                response = await client.request("POST", f"{admin}/{rid}/analyze")
                assert response.json()["analysis"] == "模拟分析"
            clock = diag.now()
            monkeypatch.setattr(diag, "now", lambda: clock + 1801)
            assert (await client.post(path, json=report, headers=h)).status_code == 403
            monkeypatch.setattr(diag, "now", lambda: clock + diag.TTL + 1)
            assert (await client.get(f"{admin}/{rid}")).status_code == 404
        finally:
            fastapi_app.dependency_overrides.pop(require_admin_token)
