"""AEWB transcript extraction and marketplace stub."""

from __future__ import annotations

import json
from pathlib import Path
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from app.deps import get_current_user
from app.main import app
from app.services import aewb_vocab
from app.services import syllabus_books as sb

_SRT = """1
00:00:01,000 --> 00:00:03,000
The shrine is hidden in the forest.

2
00:00:03,200 --> 00:00:05,800
The shrine glows at night.
"""

_SAMPLE = (
    Path(__file__).resolve().parents[3]
    / "docs"
    / "samples"
    / "aewb"
    / "shrine.aewb"
)


def test_extract_srt_orders_by_frequency():
    words = [item["word"] for item in aewb_vocab.extract_transcript_words(_SRT)]
    assert words == ["shrine", "forest", "glows", "hidden", "night"]


def test_marketplace_stub_never_purchasable():
    stub = aewb_vocab.marketplace_stub(
        {
            "id": "sample_shrine",
            "commerce": {
                "author": "ada",
                "priceCents": 990,
                "sku": "wb.ada",
                "purchasable": True,
            },
        }
    )
    assert stub is not None
    assert stub["purchasable"] is False
    assert stub["priceCents"] == 990
    assert stub["bookId"] == "sample_shrine"
    assert stub["license"] == "personal"
    assert aewb_vocab.marketplace_stub({"id": "plain"}) is None


def test_sample_header_is_in_the_catalog_shape():
    record = sb._scan_book(_SAMPLE, _SAMPLE.stat())
    assert record["id"] == "sample_shrine"
    assert record["wordCount"] == 2
    assert record["marketplace"]["author"] == "acquireenglish"
    assert record["marketplace"]["purchasable"] is False
    assert record["marketplace"]["priceCents"] == 0


def test_catalog_entry_includes_marketplace(tmp_path: Path):
    path = tmp_path / "sample_shrine.json"
    path.write_text("{}", encoding="utf-8")
    entry = sb.catalog_entry(
        {
            "id": "sample_shrine",
            "title": "神庙",
            "words": [{"word": "shrine"}],
            "commerce": {"author": "ada", "priceCents": 990, "sku": "wb.ada"},
        },
        path=path,
    )
    assert entry["marketplace"]["purchasable"] is False
    assert entry["marketplace"]["priceCents"] == 990
    assert entry["wordCount"] == 1


@pytest.mark.asyncio
async def test_build_vocab_offline_without_key(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(
        aewb_vocab,
        "resolve_deepseek",
        lambda: {"key": "", "base": "", "model": ""},
    )
    result = await aewb_vocab.build_vocab(text=_SRT, title="神庙", limit=50)
    assert result["source"] == "offline"
    assert result["format"] == "aewb"
    assert result["commerce"]["purchasable"] is False
    assert result["words"][0]["word"] == "shrine"
    assert result["words"][0]["gloss"] == ""


@pytest.mark.asyncio
async def test_build_vocab_overlays_gloss(monkeypatch: pytest.MonkeyPatch):
    async def fake_gloss(lemmas, excerpt, llm):
        assert "shrine" in lemmas
        return {"shrine": ("神庙", "The shrine glows.")}

    monkeypatch.setattr(
        aewb_vocab,
        "resolve_deepseek",
        lambda: {"key": "test", "base": "https://example.invalid", "model": "m"},
    )
    monkeypatch.setattr(aewb_vocab, "_gloss_lemmas", fake_gloss)
    result = await aewb_vocab.build_vocab(text=_SRT, title="神庙", limit=50)
    assert result["source"] == "deepseek"
    shrine = next(item for item in result["words"] if item["word"] == "shrine")
    assert shrine["gloss"] == "神庙"
    assert shrine["example"] == "The shrine glows."


@pytest.mark.asyncio
async def test_link_only_text_is_rejected():
    with pytest.raises(ValueError):
        await aewb_vocab.build_vocab(
            text="https://example.com/script.srt",
            title="",
            limit=20,
        )


def test_vocab_route_requires_auth_and_accepts_override(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(
        aewb_vocab,
        "resolve_deepseek",
        lambda: {"key": "", "base": "", "model": ""},
    )
    client = TestClient(app)
    denied = client.post(
        "/api/wordbooks/vocab-from-text",
        json={"text": _SRT, "title": "神庙"},
    )
    assert denied.status_code == 401

    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=1,
        email="learner@example.com",
    )
    try:
        ok = client.post(
            "/api/wordbooks/vocab-from-text",
            json={"text": _SRT, "title": "神庙", "limit": 40},
        )
        assert ok.status_code == 200
        body = ok.json()
        assert body["source"] == "offline"
        assert body["words"][0]["word"] == "shrine"
        assert body["commerce"]["purchasable"] is False
        blocked = client.post(
            "/api/wordbooks/vocab-from-text",
            json={"text": "https://example.com/only"},
        )
        assert blocked.status_code == 422
    finally:
        app.dependency_overrides.pop(get_current_user, None)


def test_gloss_parser_drops_words_not_in_the_text():
    parsed = aewb_vocab._parse_gloss_payload(
        json.dumps(
            {
                "words": [
                    {"word": "shrine", "gloss": "神庙", "example": "The shrine."},
                    {"word": "dragon", "gloss": "龙", "example": "nope"},
                ]
            }
        ),
        {"shrine"},
    )
    assert parsed == {"shrine": ("神庙", "The shrine.")}
