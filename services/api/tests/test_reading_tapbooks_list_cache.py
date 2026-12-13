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
