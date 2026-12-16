"""Shelf list must not re-parse every OCR book.json when catalog already covers them."""

from __future__ import annotations

import asyncio
import json
from pathlib import Path

import gzip

from fastapi import Response
from starlette.requests import Request

from app.routers import reading_tapbooks as tb


def _req(headers: dict[str, str] | None = None) -> Request:
    raw = [(k.lower().encode(), v.encode()) for k, v in (headers or {}).items()]
    return Request({"type": "http", "method": "GET", "headers": raw, "path": "/"})


def test_scan_skips_known_catalog_ids(tmp_path: Path, monkeypatch):
    root = tmp_path / "reading" / "tapbooks"
    known = root / "known-book"
    known.mkdir(parents=True)
    (known / "book.json").write_text(
        json.dumps(
            {
                "book_id": "known-book",
                "title": "Known",
                "level": "A1",
                "pages": [{"index": 1}],
            }
        ),
        encoding="utf-8",
    )
    fresh = root / "fresh-book"
    fresh.mkdir(parents=True)
    (fresh / "book.json").write_text(
        json.dumps(
            {
                "book_id": "fresh-book",
                "title": "Fresh Title",
                "level": "A2",
                "pages": [{"index": 1}, {"index": 2}],
            }
        ),
        encoding="utf-8",
    )

    monkeypatch.setattr(tb, "_tapbooks_root", lambda: root)
    found = tb._scan_packaged_books(known_ids={"known-book"})
    ids = {row["book_id"] for row in found}
    assert "known-book" not in ids
    assert "fresh-book" in ids
    fresh_row = next(row for row in found if row["book_id"] == "fresh-book")
    assert fresh_row["title"] == "Fresh Title"
    assert fresh_row["page_count"] == 2


def test_list_tapbooks_uses_short_ttl_cache(tmp_path: Path, monkeypatch):
    root = tmp_path / "reading" / "tapbooks"
    root.mkdir(parents=True)
    (root / "catalog.json").write_text(
        json.dumps(
            {
                "version": 1,
                "books": [
                    {
                        "book_id": "alpha",
                        "title": "Alpha",
                        "level": "A1",
                        "page_count": 3,
                    }
                ],
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(tb, "_tapbooks_root", lambda: root)
    tb._list_cache_at = 0.0
    tb._list_cache_payload = None
    tb._list_gzip_cache = None

    first = asyncio.run(tb.list_tapbooks(_req(), Response()))
    assert first["count"] == 1
    assert first["books"][0]["book_id"] == "alpha"

    # Mutate catalog on disk; cached payload should still win within TTL.
    (root / "catalog.json").write_text(
        json.dumps({"version": 1, "books": []}),
        encoding="utf-8",
    )
    second = asyncio.run(tb.list_tapbooks(_req(), Response()))
    assert second["count"] == 1
    assert second is first


def test_list_tapbooks_gzip_and_etag(tmp_path: Path, monkeypatch):
    root = tmp_path / "reading" / "tapbooks"
    root.mkdir(parents=True)
    (root / "catalog.json").write_text(
        json.dumps(
            {
                "version": 1,
                "books": [
                    {"book_id": "alpha", "title": "Alpha", "page_count": 1}
                ],
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(tb, "_tapbooks_root", lambda: root)
    tb._list_cache_at = 0.0
    tb._list_cache_payload = None
    tb._list_gzip_cache = None

    gz = asyncio.run(
        tb.list_tapbooks(_req({"accept-encoding": "gzip"}), Response())
    )
    assert isinstance(gz, Response)
    assert gz.headers["content-encoding"] == "gzip"
    body = json.loads(gzip.decompress(gz.body))
    assert body["count"] == 1

    etag = gz.headers["etag"]
    again = asyncio.run(
        tb.list_tapbooks(_req({"accept-encoding": "gzip", "if-none-match": etag}), Response())
    )
    assert again.status_code == 304


def test_real_jacket_beats_an_interior_spread(tmp_path, monkeypatch):
    monkeypatch.setattr(tb, "_tapbooks_root", lambda: tmp_path)
    for name in ("assets/page-001.jpg", "v1/page-001.jpg", "v2/cover.webp"):
        path = tmp_path / "book" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()
    assert tb._cover_relpath_for("book", "assets/page-001.jpg") == "v2/cover.webp"
    assert tb._cover_relpath_for("book", "cover.jpg") == "v2/cover.webp"


def test_changed_cover_invalidates_cached_list():
    rows = [{"book_id": "book", "cover_url": "assets/page-001.jpg"}]
    before = tb._list_etag({"books": rows})
    rows[0]["cover_url"] = "cover.jpg"
    assert tb._list_etag({"books": rows}) != before


def test_shelf_thumbnails_are_optional_and_invalidated(tmp_path, monkeypatch):
    import pymupdf
    from scripts.build_shelf_thumbnails import prepare

    monkeypatch.setattr(tb, "_tapbooks_root", lambda: tmp_path)
    monkeypatch.setattr(tb.settings, "media_public_base", "https://example.test")
    directory = tmp_path / "book"
    directory.mkdir()
    image = pymupdf.Pixmap(pymupdf.csRGB, 900, 1200, bytes(range(256)) * 12656 + bytes(64), False)
    source = directory / "cover.jpg"
    source.write_bytes(image.tobytes("jpeg", jpg_quality=99))
    original = source.read_bytes()
    assert tb._shelf_cover("book", source.name) == source.name
    assert prepare(directory, source.name) > 0
    assert prepare(directory, source.name) == 0
    assert source.read_bytes() == original
    thumbnail = directory / tb._shelf_cover("book", source.name)
    assert pymupdf.Pixmap(str(thumbnail)).width <= 420
    source.write_bytes(original + b" ")
    assert tb._shelf_cover("book", source.name) == source.name


def test_detail_revalidates_when_missing_oss_assets_become_local(tmp_path, monkeypatch):
    directory = tmp_path / "lake"
    assets = directory / "v3"
    assets.mkdir(parents=True)
    page = {"image": "v3/page-001.jpg", "englishAudio": "v3/voice.mp3"}
    (directory / "book.json").write_text(
        json.dumps({"book_id": "lake", "pages": [page]}), encoding="utf-8"
    )
    monkeypatch.setattr(tb, "_tapbooks_root", lambda: tmp_path)
    monkeypatch.setattr(tb.settings, "media_public_base", "https://reader.test/")
    monkeypatch.setattr(
        tb.cm,
        "public_url",
        lambda ns, rel, **_kwargs: f"https://oss.test/{ns}/{rel}",
    )

    remote = asyncio.run(tb.get_tapbook("lake", _req()))
    assert json.loads(remote.body)["pages"][0]["image_url"].startswith("https://oss.test/")
    (assets / "page-001.jpg").touch()
    (assets / "cover.jpg").touch()
    req = _req({"If-None-Match": remote.headers["etag"], "Accept-Encoding": "gzip"})
    restored = asyncio.run(tb.get_tapbook("lake", req))
    assert restored.status_code == 200
    assert restored.headers["etag"] != remote.headers["etag"]
    assert restored.headers["content-encoding"] == "gzip"
    payload = json.loads(gzip.decompress(restored.body))
    base = "https://oss.test/reading/tapbooks/lake"
    assert payload["cover_url"] == f"{base}/v3/cover.jpg"
    assert payload["pages"][0]["image_url"] == f"{base}/v3/page-001.jpg"
    assert payload["pages"][0]["english_audio_url"] == f"{base}/v3/voice.mp3"
    unchanged = _req({"If-None-Match": restored.headers["etag"]})
    assert asyncio.run(tb.get_tapbook("lake", unchanged)).status_code == 304
    (assets / "voice.mp3").touch()
    # A local file appearing must not rewrite the URL off OSS.
    still_oss = asyncio.run(tb.get_tapbook("lake", unchanged))
    assert still_oss.status_code == 304
