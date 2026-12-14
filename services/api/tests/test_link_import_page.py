import httpx
import pytest

from app import link_import
from app.services import recommended_bilibili


@pytest.fixture
def upstream(monkeypatch):
    def install(status):
        async def get(client, url, **kwargs):
            if status == "timeout":
                raise httpx.ReadTimeout("test timeout")
            return httpx.Response(status, request=httpx.Request("GET", url), json={
                "code": 0, "data": {"bvid": "BVabc", "title": "Test", "pages": [
                    {"page": 1, "duration": 11}, {"page": 2, "duration": 22},
                ]},
            })
        monkeypatch.setattr(httpx.AsyncClient, "get", get)
    return install


async def test_preserve_selected_episode(upstream):
    upstream(200)
    row = await link_import.import_link("https://www.bilibili.com/video/BVabc/?p=2")
    assert row.external_id == "BVabc-p2" and row.watch_url.endswith("?p=2")
    assert row.duration_sec == 22
    with pytest.raises(ValueError, match="分集"):
        await link_import.import_link("https://www.bilibili.com/video/BVabc/?p=3")


@pytest.mark.parametrize("status", [412, 429, "timeout"])
async def test_restricted_import_only_uses_exact_catalog_record(upstream, monkeypatch, status):
    upstream(status)
    monkeypatch.setattr(recommended_bilibili, "load_catalog", lambda: [
        {"videos": [{"bvid": "BVabc", "title": "Course", "duration_sec": 31}]}
    ])
    item = await link_import.import_link("BVabc")
    assert item.title == "Course" and item.duration_sec == 31
    assert not item.subtitle_en_srt and not item.subtitle_zh_srt
    for raw in ["BVother", "https://www.bilibili.com/video/BVabc?p=2"]:
        with pytest.raises(httpx.ReadTimeout if status == "timeout" else httpx.HTTPStatusError):
            await link_import.import_link(raw)
