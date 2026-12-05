"""Word flashcard collection: pool → card → attempt → quota gate."""

from __future__ import annotations

import os
import tempfile
from types import SimpleNamespace

_TMP_DB = os.path.join(tempfile.gettempdir(), "ae_flashcards_test.db")
if os.path.exists(_TMP_DB):
    os.remove(_TMP_DB)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TMP_DB}"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.deps import get_current_user  # noqa: E402
from app.main import app  # noqa: E402
from app.services import flashcard_story  # noqa: E402

_WORDS = ["lantern", "octopus", "subway", "umbrella", "receipt"]

_STORY = {
    "story_zh": "早高峰的地铁里，一只穿西装的章鱼撑着雨伞给乘客算命，"
    "它翻出一张皱巴巴的收据当护身符，车厢灯突然全灭，只剩它头顶的灯笼还亮着。",
    "plan": {
        "who": "穿西装的章鱼",
        "where": "早高峰的地铁车厢",
        "when": "周一早上八点",
        "what": "章鱼给乘客算命",
        "why": "它想赚够钱买一副手套",
        "how": "用一张收据当护身符作法",
    },
    "slots": [
        {"n": 1, "word": "octopus", "meaning": "章鱼", "sentence": 1},
        {"n": 2, "word": "subway", "meaning": "地铁", "sentence": 1},
        {"n": 3, "word": "umbrella", "meaning": "雨伞", "sentence": 1},
        {"n": 4, "word": "receipt", "meaning": "收据", "sentence": 2},
        {"n": 5, "word": "lantern", "meaning": "灯笼", "sentence": 2},
    ],
}


@pytest.fixture()
def client(monkeypatch):
    async def fake_story(words):
        used = {w["lemma"] for w in words}
        return {
            "story_zh": _STORY["story_zh"],
            "plan": _STORY["plan"],
            "slots": [s for s in _STORY["slots"] if s["word"] in used],
        }

    monkeypatch.setattr(flashcard_story, "generate_story", fake_story)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=4242, email="flashcard@example.com"
    )
    with TestClient(app) as c:
        yield c
    app.dependency_overrides.pop(get_current_user, None)


def _collect(client, words):
    ids = []
    for word in words:
        resp = client.post(
            "/api/flashcards/pool",
            json={"lemma": word, "gloss": "测试释义", "module": "vocab"},
        )
        assert resp.status_code == 201, resp.text
        ids.append(resp.json()["id"])
    return ids


def test_pool_is_idempotent(client):
    first = _collect(client, ["lantern"])
    again = client.post("/api/flashcards/pool", json={"lemma": "Lantern"})
    assert again.json()["already"] is True
    assert again.json()["id"] == first[0]


def test_create_card_and_grade(client):
    ids = _collect(client, _WORDS)
    assert len(client.get("/api/flashcards/pool").json()["candidates"]) == 5

    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 201, resp.text
    card = resp.json()["card"]
    assert card["status"] == "READY"
    assert len(card["words"]) == 5
    assert card["story_zh"].startswith("早高峰")
    assert resp.json()["quota"]["free_used"] == 1

    # Consumed candidates leave the pool.
    assert client.get("/api/flashcards/pool").json()["candidates"] == []

    listed = client.get("/api/flashcards").json()["cards"]
    assert len(listed) == 1

    answer = (
        "On Monday morning an octopus in a suit stood on the subway floor, "
        "holding an umbrella, and read a passenger's future from a crumpled receipt "
        "while a small lantern glowed above its head."
    )
    graded = client.post(f"/api/flashcards/{card['id']}/attempt", json={"answer_en": answer})
    assert graded.status_code == 200, graded.text
    body = graded.json()
    assert body["coverage"]["missed"] == []
    assert body["score"] >= 60


def test_partial_coverage_flags_missing_words(client):
    ids = _collect(client, ["violin", "penguin", "tram"])
    card = client.post("/api/flashcards", json={"pool_ids": ids}).json()["card"]
    graded = client.post(
        f"/api/flashcards/{card['id']}/attempt",
        json={"answer_en": "A penguin sat in the tram and read a book quietly."},
    ).json()
    assert graded["coverage"]["missed"] == ["violin"]
    assert graded["score"] < 100


def test_requires_three_to_five_words(client):
    ids = _collect(client, ["lantern", "octopus"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 422


def test_free_quota_blocks_fourth_card(client):
    from app.database import SessionLocal
    from app.models import UserFlashcardQuota
    import asyncio

    async def bump():
        async with SessionLocal() as session:
            row = await session.get(UserFlashcardQuota, 4242)
            if row is None:
                row = UserFlashcardQuota(user_id=4242)
                session.add(row)
            row.free_used = row.free_limit
            await session.commit()

    asyncio.get_event_loop().run_until_complete(bump())
    ids = _collect(client, ["alpha", "beta", "gamma"])
    resp = client.post("/api/flashcards", json={"pool_ids": ids})
    assert resp.status_code == 402
