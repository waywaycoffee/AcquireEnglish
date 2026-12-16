import httpx
import pytest
from fastapi import FastAPI

from app.deps_admin import require_admin_token
from app.routers.admin_analytics import router


@pytest.mark.asyncio
async def test_coach_costs_require_admin_and_respect_dates(tmp_path, monkeypatch):
    db = tmp_path / "charges.sqlite3"
    monkeypatch.setenv("AE_COACH_COST_DB", str(db))
    app = FastAPI()
    app.include_router(router)
    url = "/admin/usage/digital-human"
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        for suffix in ("", "?download=true"):
            assert (await client.get(url + suffix)).status_code in {403, 503}
        app.dependency_overrides[require_admin_token] = lambda: "admin"
        assert (await client.get(url)).json()["active"] is False
        assert not db.exists()
        import digital_human_usage as usage
        await usage.record_usage_async(
            source="oral", provider="dashscope", model="qwen-audio-3.1-tts-flash",
            kind="tts", teacher="mia", request_id="never-export-this",
            usage={"input_tokens": 5, "output_tokens": 20, "transcript": "no-secret-text"},
        )
        current = await client.get(url)
        assert current.status_code == 200
        assert "no-store" in current.headers["cache-control"]
        assert current.json()["models"][0]["price_cny"] == pytest.approx(.0002475)
        assert current.json()["paid_cny"] is None
        assert (await client.get(url + "?day=2000-01-01")).json()["models"] == []
        assert (await client.get(url + "?day=2026-02-29")).status_code == 422
        report = await client.get(url + "?download=true")
        assert report.headers["content-disposition"].startswith("attachment;")
        assert "no-store" in report.headers["cache-control"]
        assert "qwen-audio-3.1-tts-flash" in report.text
        assert "never-export-this" not in report.text and "no-secret-text" not in report.text


@pytest.mark.asyncio
async def test_import_only_dedicated_daily_totals_once(tmp_path, monkeypatch):
    monkeypatch.setenv("AE_COACH_COST_DB", str(tmp_path / "private.sqlite3"))
    app = FastAPI()
    app.include_router(router)
    url = "/admin/usage/digital-human"
    bills = url + "/bills"
    body = "day,provider,model,paid_cny\n2026-12-16,dashscope,qwen-max,0.04\n"
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        assert (await client.post(bills, json=body)).status_code in {403, 503}
        app.dependency_overrides[require_admin_token] = lambda: "admin"
        for text in (body, "\ufeff" + body):
            assert (await client.post(bills, json=text)).json() == {"days_and_models": 1}
        for bad in (body.replace("0.04", "9"), body.replace("paid_cny", "tag,paid_cny"),
                    body.replace("0.04", "NaN"), body.replace("0.04", "2,more")):
            assert (await client.post(bills, json=bad)).status_code == 422
        got = (await client.get(url + "?day=2026-12-16")).json()
        assert got["paid_cny"] == .04 and got["paid_lines"] == 1
        assert got["models"] == []
