import json
from pathlib import Path

import pytest
from httpx import ASGITransport, AsyncClient

from app.config import settings
from app.main import app


@pytest.mark.asyncio
async def test_illustrations_manifest_serves_urls(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    slug = "se-l-frank-baum-the-wonderful-wizard-of-oz-deadbeef"
    ill = tmp_path / "reading" / "illustrations" / slug
    ill.mkdir(parents=True)
    img = ill / "ch01.jpg"
    img.write_bytes(b"\xff\xd8\xff" + b"x" * 400)
    manifest = {
        "doc_id": "se:l-frank-baum/the-wonderful-wizard-of-oz",
        "slug": slug,
        "title": "The Wonderful Wizard of Oz",
        "license": "Public domain",
        "chapters": [
            {
                "chapter_index": 1,
                "chapter_title": "Chapter I",
                "relative": f"illustrations/{slug}/ch01.jpg",
                "caption": "Dorothy",
            }
        ],
    }
    (ill / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    index = {manifest["doc_id"]: manifest}
    (
        tmp_path / "reading" / "illustrations" / "index.json"
    ).write_text(json.dumps(index), encoding="utf-8")

    async with AsyncClient(
        transport=ASGITransport(app=app), base_url="http://test"
    ) as client:
        r = await client.get(
            "/api/reading/illustrations/manifest",
            params={"doc_id": manifest["doc_id"]},
        )
    assert r.status_code == 200
    data = r.json()
    assert data["chapters"][0]["image_url"] is not None
    assert data["chapters"][0]["image_url"].endswith("ch01.jpg")