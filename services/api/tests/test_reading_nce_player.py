"""nce-player manifest adaptation + demo endpoint."""

from __future__ import annotations

import json
from pathlib import Path

import pytest
from httpx import ASGITransport, AsyncClient

from app.main import app
from app.routers.reading_nce_player import pack_to_nce_manifest


def test_pack_to_nce_manifest_segments():
    pack = {
        "doc_id": "doc-a",
        "voice": "longanfengyue",
        "page_index": 0,
        "sentences": [
            {
                "text": "Hello world.",
                "audio_url": "https://example.com/a.mp3",
                "ready": True,
            },
            {"text": "Goodbye.", "audio_url": "", "ready": False},
        ],
    }
    out = pack_to_nce_manifest(pack, title="T")
    assert out["schemaVersion"] == 1
    assert out["mode"] == "segments"
    assert out["title"] == "T"
    assert len(out["sentences"]) == 2
    assert out["sentences"][0]["en"] == "Hello world."
    assert out["sentences"][0]["audioUrl"].endswith("a.mp3")


@pytest.mark.asyncio
async def test_demo_manifest_endpoint():
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        res = await client.get("/api/reading/nce-player/demo")
    assert res.status_code == 200
    data = res.json()
    assert data.get("schemaVersion") == 1
    assert isinstance(data.get("sentences"), list)
    assert data["sentences"]


@pytest.mark.asyncio
async def test_static_player_index():
    player = (
        Path(__file__).resolve().parents[3] / "tools" / "nce_flow" / "player" / "index.html"
    )
    if not player.is_file():
        pytest.skip("player assets not present")
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        res = await client.get("/api/reading/nce-player/static/index.html")
    assert res.status_code == 200
    body = res.content.decode("utf-8", errors="ignore")
    assert "AcquireNce" in body or "句子点读" in body
