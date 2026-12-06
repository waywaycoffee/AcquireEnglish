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
    # 词书目录会随内容增删，这里取当前 first item 的 id，避免写死已下架的书。
    book_id = sb.build_catalog(refresh=True)["items"][0]["id"]
    cover_rel = f"wordbook-covers/{book_id}.jpg"
    cover_url = (
        f"https://acquireenglish.curlhairai.com/media/misc/{cover_rel}"
    )
    reg = tmp_path / "registry.json"
    reg.write_text(
        json.dumps(
            {
                "version": 1,
                "items": {
                    book_id: {
                        "relative": cover_rel,
                        "coverUrl": cover_url,
                        "source": "ai",
                    }
                },
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(wc, "registry_path", lambda: reg)
    wc.reset_cover_cache()
    url = wc.cover_url_for(book_id)
    assert url.startswith("http")
    assert cover_rel in url
    catalog = sb.build_catalog(refresh=True)
    item = next(row for row in catalog["items"] if row["id"] == book_id)
    assert item["coverUrl"] == url
    header = sb.book_path(book_id).read_text(encoding="utf-8")[:240]
    assert '"coverUrl"' not in header
    assert wc.cover_url_for("missing_book_id") == ""
    reg.write_text(
        json.dumps(
            {
                "version": 1,
                "items": {
                    book_id: {
                        "relative": cover_rel,
                        "coverUrl": "",
                        "source": "miss",
                    }
                },
            }
        ),
        encoding="utf-8",
    )
    wc.reset_cover_cache()
    assert wc.cover_url_for(book_id) == ""
