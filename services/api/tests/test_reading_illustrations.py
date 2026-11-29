import hashlib
import json
from pathlib import Path

import pytest
from httpx import ASGITransport, AsyncClient

from app.config import settings
from app.main import app


def _catalog_id(source_id: str) -> str:
    digest = hashlib.sha1(source_id.encode("utf-8")).hexdigest()[:16]
    return f"catalog_{digest}"


def _write_pack(tmp_path: Path, *, doc_id: str, slug: str, title: str) -> None:
    ill = tmp_path / "reading" / "illustrations" / slug
    ill.mkdir(parents=True)
    img = ill / "ch01.jpg"
    img.write_bytes(b"\xff\xd8\xff" + b"x" * 400)
    manifest = {
        "doc_id": doc_id,
        "slug": slug,
        "title": title,
        "license": "Public domain",
        "chapters": [
            {
                "chapter_index": 1,
                "chapter_title": "Chapter I",
                "relative": f"illustrations/{slug}/ch01.jpg",
                "caption": "Plate",
            }
        ],
    }
    (ill / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    index_path = tmp_path / "reading" / "illustrations" / "index.json"
    index: dict = {}
    if index_path.is_file():
        index = json.loads(index_path.read_text(encoding="utf-8"))
    index[doc_id] = manifest
    index_path.write_text(json.dumps(index), encoding="utf-8")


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


@pytest.mark.asyncio
async def test_catalog_stable_id_and_title_resolve_to_package(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    wizard = "se:l-frank-baum/the-wonderful-wizard-of-oz"
    alice = "se:lewis-carroll/alices-adventures-in-wonderland"
    _write_pack(
        tmp_path,
        doc_id=wizard,
        slug="se-l-frank-baum-the-wonderful-wizard-of-oz-00e44c299d02edf8",
        title="The Wonderful Wizard of Oz",
    )
    _write_pack(
        tmp_path,
        doc_id=alice,
        slug="se-lewis-carroll-alices-adventures-in-wonderland-8d5085e17de88ad3",
        title="Alice's Adventures in Wonderland",
    )

    async with AsyncClient(
        transport=ASGITransport(app=app), base_url="http://test"
    ) as client:
        by_hash = await client.get(
            "/api/reading/illustrations/manifest",
            params={"doc_id": _catalog_id(wizard)},
        )
        by_new = await client.get(
            "/api/reading/illustrations/manifest",
            params={"doc_id": _catalog_id(f"se-new:{alice[3:]}")},
        )
        by_title = await client.get(
            "/api/reading/illustrations/manifest",
            params={
                "doc_id": "catalog_deadbeefdeadbeef",
                "title": "The Wonderful Wizard of Oz（绿野仙踪）",
            },
        )
        by_zh = await client.get(
            "/api/reading/illustrations/manifest",
            params={
                "doc_id": "import_alice_epub",
                "title_zh": "爱丽丝漫游奇境",
            },
        )
        by_path = await client.get(
            "/api/reading/illustrations/manifest",
            params={
                "doc_id": "import_local",
                "source_path": "books/l-frank-baum/the-wonderful-wizard-of-oz.epub",
            },
        )
        missing = await client.get(
            "/api/reading/illustrations/manifest",
            params={"doc_id": "catalog_notabook000000", "title": "Pride and Prejudice"},
        )

    assert by_hash.status_code == 200
    assert by_hash.json()["doc_id"] == wizard
    assert by_hash.json()["chapters"][0]["image_url"].endswith("ch01.jpg")
    assert by_new.status_code == 200
    assert by_new.json()["doc_id"] == alice
    assert by_title.status_code == 200
    assert by_title.json()["doc_id"] == wizard
    assert by_zh.status_code == 200
    assert by_zh.json()["doc_id"] == alice
    assert by_path.status_code == 200
    assert by_path.json()["doc_id"] == wizard
    assert missing.status_code == 404