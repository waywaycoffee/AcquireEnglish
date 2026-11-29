"""Cover registry overlays the catalog without rewriting word lists."""

from __future__ import annotations

import json

from app.services import syllabus_books as sb
from app.services import wordbook_covers as wc


def test_catalog_items_include_cover_field():
    catalog = sb.build_catalog(refresh=True)
    assert catalog["count"] >= 1
    item = catalog["items"][0]
    assert "coverUrl" in item
    assert isinstance(item["coverUrl"], str)


def test_registry_cover_attaches_without_rewriting_words(monkeypatch, tmp_path):
    reg = tmp_path / "registry.json"
    reg.write_text(
        json.dumps(
            {
                "version": 1,
                "items": {
                    "cet4_core": {
                        "relative": "wordbook-covers/cet4_core.jpg",
                        "coverUrl": "https://acquireenglish.curlhairai.com/media/misc/wordbook-covers/cet4_core.jpg",
                        "source": "ai",
                    }
                },
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(wc, "registry_path", lambda: reg)
    wc.reset_cover_cache()
    url = wc.cover_url_for("cet4_core")
    assert url.startswith("http")
    assert "wordbook-covers/cet4_core" in url
    catalog = sb.build_catalog(refresh=True)
    item = next(row for row in catalog["items"] if row["id"] == "cet4_core")
    assert item["coverUrl"] == url
    header = sb.book_path("cet4_core").read_text(encoding="utf-8")[:240]
    assert '"coverUrl"' not in header
    assert wc.cover_url_for("missing_book_id") == ""
    reg.write_text(
        json.dumps(
            {
                "version": 1,
                "items": {
                    "cet4_core": {
                        "relative": "wordbook-covers/cet4_core.jpg",
                        "coverUrl": "",
                        "source": "miss",
                    }
                },
            }
        ),
        encoding="utf-8",
    )
    wc.reset_cover_cache()
    assert wc.cover_url_for("cet4_core") == ""
