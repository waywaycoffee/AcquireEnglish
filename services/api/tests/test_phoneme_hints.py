"""Word -> phoneme demo hints（CMUdict）. """

from __future__ import annotations

from fastapi.testclient import TestClient

from app.main import app
from app.services import phoneme_hints
from app.services.phoneme_hints import hints_for_word, hints_for_words


def test_single_words():
    assert hints_for_word("father") == ["/ð/", "/f/"]
    assert hints_for_word("school") == ["/l/", "/uː/"]
    assert hints_for_word("thought") == ["/θ/"]
    assert hints_for_word("swamp") == ["/w/"]


def test_silent_and_borrowed_edges():
    # talk 的 l 不发音、who 的 w 不发音、school 的 ch 读 /k/
    assert "/l/" not in hints_for_word("talk")
    assert "/w/" not in hints_for_word("who")
    assert "/tʃ/" not in hints_for_word("school")


def test_normalize_and_missing():
    assert hints_for_word("  Father! ") == ["/ð/", "/f/"]
    assert hints_for_word("") == []
    assert hints_for_word("zzzzqqq") == []
    hints, missing = hints_for_words(["father", "zzzzqqq", ""])
    assert hints == {"father": ["/ð/", "/f/"]}
    assert missing == ["zzzzqqq"]


def test_er_counts_as_r():
    # ARPAbet 把美音 r 化元音记作 ER，不能漏
    assert "/r/" in hints_for_word("arrest")
    assert "/r/" in hints_for_word("bird")


def test_api_post_hints():
    with TestClient(app) as client:
        res = client.post(
            "/api/phoneme/hints",
            json={"words": ["father", "school", "zzzzqqq"]},
        )
    assert res.status_code == 200
    body = res.json()
    assert body["hints"]["father"] == ["/ð/", "/f/"]
    assert body["hints"]["school"] == ["/l/", "/uː/"]
    assert body["missing"] == ["zzzzqqq"]
    assert body["version"] == phoneme_hints.VERSION


def test_api_get_one_word():
    with TestClient(app) as client:
        res = client.get("/api/phoneme/hints/thought")
    assert res.status_code == 200
    assert res.json()["hints"]["thought"] == ["/θ/"]


def test_api_rejects_too_many_words():
    with TestClient(app) as client:
        res = client.post(
            "/api/phoneme/hints",
            json={"words": ["cat"] * 201},
        )
    assert res.status_code == 422


def _ev(**kw):
    base = {
        "kind": "exposure",
        "word": "think",
        "phonemes": ["/θ/"],
        "source": "lexicon",
        "char": "emma",
        "surface": "peer_oral",
    }
    base.update(kw)
    return base


def test_api_events_anonymous_is_skipped_not_rejected():
    # 匿名不上报，但也不返回 401：App 端未登录时不必特判
    with TestClient(app) as client:
        res = client.post("/api/phoneme/hints/events", json={"events": [_ev()]})
    assert res.status_code == 200
    assert res.json() == {"accepted": 0, "skipped": 1, "reason": "anonymous"}


def test_api_events_rejects_bad_payload():
    with TestClient(app) as client:
        too_many = client.post(
            "/api/phoneme/hints/events", json={"events": [_ev()] * 101}
        )
        empty = client.post("/api/phoneme/hints/events", json={"events": []})
        bad_kind = client.post(
            "/api/phoneme/hints/events", json={"events": [_ev(kind="hover")]}
        )
    assert too_many.status_code == 422
    assert empty.status_code == 422
    assert bad_kind.status_code == 422
