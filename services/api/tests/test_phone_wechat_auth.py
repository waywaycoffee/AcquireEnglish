import os

# Isolate DB + mocks before app settings / engine are constructed.
os.environ["DATABASE_URL"] = "sqlite+aiosqlite:///./test_phone_wechat_auth.db"
os.environ["AUTH_SMS_MOCK"] = "true"
os.environ["AUTH_WECHAT_MOCK"] = "true"

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient

import app.models  # noqa: F401 — register metadata before create_all
from app.config import settings
from app.database import Base, engine
from app.main import app as fastapi_app


@pytest.fixture(autouse=True)
def _auth_mocks(monkeypatch):
    """全量跑时 settings 可能已被别的模块固化，这里强制打开短信/微信 mock。"""
    monkeypatch.setattr(settings, "auth_wechat_mock", True)
    monkeypatch.setattr(settings, "auth_sms_mock", True)


@pytest_asyncio.fixture(autouse=True)
async def _prepare_db():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


@pytest.mark.asyncio
async def test_sms_login_auto_registers():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        send = await client.post("/api/auth/sms/send", json={"phone": "13900001111"})
        assert send.status_code == 200
        body = send.json()
        assert body["ok"] is True
        code = body.get("debug_code") or "123456"
        login = await client.post(
            "/api/auth/sms/login",
            json={"phone": "13900001111", "code": code},
        )
        assert login.status_code == 200, login.text
        data = login.json()
        assert data["access_token"]
        assert data["is_new_user"] is True
        assert data["user"]["phone"] in {"+8613900001111", "13900001111"}

        headers = {"Authorization": f"Bearer {data['access_token']}"}
        claim = await client.post("/api/commerce/trial/claim-welcome", headers=headers)
        assert claim.status_code == 200, claim.text

        assets = await client.get("/api/assets", headers=headers)
        assert assets.status_code == 200, assets.text
        body = assets.json()
        assert body["wallet"]["balance_credits"] >= 50
        assert body["active_membership"] is not None
        assert any(
            row.get("asset_kind") == "coach_quota" for row in body.get("entitlements", [])
        )

        send2 = await client.post("/api/auth/sms/send", json={"phone": "13900001111"})
        code2 = send2.json().get("debug_code") or "123456"
        again = await client.post(
            "/api/auth/sms/login",
            json={"phone": "13900001111", "code": code2},
        )
        assert again.status_code == 200
        assert again.json()["is_new_user"] is False


@pytest.mark.asyncio
async def test_wechat_login_auto_registers():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        first = await client.post(
            "/api/auth/wechat/login",
            json={"code": "dev_wx_user_1", "nickname": "测试微信"},
        )
        assert first.status_code == 200, first.text
        data = first.json()
        assert data["is_new_user"] is True
        assert data["user"]["wechat_bound"] is True
        assert data["user"]["display_name"] == "测试微信"

        headers = {"Authorization": f"Bearer {data['access_token']}"}
        claim = await client.post("/api/commerce/trial/claim-welcome", headers=headers)
        assert claim.status_code == 200, claim.text

        assets = await client.get("/api/assets", headers=headers)
        assert assets.status_code == 200
        assert assets.json()["wallet"]["balance_credits"] >= 50

        second = await client.post(
            "/api/auth/wechat/login",
            json={"code": "dev_wx_user_1"},
        )
        assert second.status_code == 200
        assert second.json()["is_new_user"] is False
        assert second.json()["user"]["id"] == data["user"]["id"]


@pytest.mark.asyncio
async def test_wechat_mp_login_auto_registers():
    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        first = await client.post(
            "/api/auth/wechat/mp-login",
            json={"code": "dev_mp_user_1", "device_label": "wechat-miniprogram"},
        )
        assert first.status_code == 200, first.text
        data = first.json()
        assert data["is_new_user"] is True
        assert data["access_token"]
        assert data["user"]["display_name"]

        second = await client.post(
            "/api/auth/wechat/mp-login",
            json={"code": "dev_mp_user_1"},
        )
        assert second.status_code == 200
        assert second.json()["is_new_user"] is False
        assert second.json()["user"]["id"] == data["user"]["id"]


@pytest.mark.asyncio
async def test_revoked_session_keeps_existing_login():
    """Device-cap revoke must not turn an already-signed-in phone into 401."""
    from app.security import decode_access_token_full

    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        send = await client.post("/api/auth/sms/send", json={"phone": "13900002222"})
        code = send.json().get("debug_code") or "123456"
        login = await client.post(
            "/api/auth/sms/login",
            json={"phone": "13900002222", "code": code, "device_id": "phone-a"},
        )
        assert login.status_code == 200, login.text
        token = login.json()["access_token"]
        headers = {"Authorization": f"Bearer {token}"}
        _email, sid = decode_access_token_full(token)
        assert sid
        revoked = await client.delete(f"/api/auth/sessions/{sid}", headers=headers)
        assert revoked.status_code == 200, revoked.text
        me = await client.get("/api/auth/me", headers=headers)
        assert me.status_code == 200, me.text


@pytest.mark.asyncio
async def test_expired_token_can_refresh_without_password():
    from datetime import datetime, timedelta, timezone

    from jose import jwt

    from app.security import ALGORITHM

    transport = ASGITransport(app=fastapi_app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        send = await client.post("/api/auth/sms/send", json={"phone": "13900003333"})
        code = send.json().get("debug_code") or "123456"
        login = await client.post(
            "/api/auth/sms/login",
            json={"phone": "13900003333", "code": code, "device_id": "phone-b"},
        )
        assert login.status_code == 200, login.text
        email = login.json()["user"]["email"]
        expired = jwt.encode(
            {
                "sub": email,
                "exp": datetime.now(timezone.utc) - timedelta(days=3),
            },
            settings.secret_key,
            algorithm=ALGORITHM,
        )
        refreshed = await client.post(
            "/api/auth/refresh",
            headers={"Authorization": f"Bearer {expired}"},
            json={"device_id": "phone-b", "device_label": "android"},
        )
        assert refreshed.status_code == 200, refreshed.text
        next_token = refreshed.json()["access_token"]
        assert next_token
        me = await client.get(
            "/api/auth/me",
            headers={"Authorization": f"Bearer {next_token}"},
        )
        assert me.status_code == 200, me.text
        junk = await client.post(
            "/api/auth/refresh",
            headers={"Authorization": "Bearer not-a-token"},
            json={},
        )
        assert junk.status_code == 401


def test_aliyun_phone_normalization_and_provider_labels():
    from app.services.aliyun_sms import _phone_for_aliyun
    from app.services.phone_auth import sms_provider

    assert _phone_for_aliyun("+8613900011111") == "13900011111"
    assert sms_provider() == "mock"
