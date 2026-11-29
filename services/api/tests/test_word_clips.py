from __future__ import annotations

from fastapi.testclient import TestClient

from app.main import app
from app.services import word_clip_store


client = TestClient(app)


def test_search_apple_hit() -> None:
    # Ensure seed DB is usable even if a prior empty DB exists in tmp.
    word_clip_store._db_path().unlink(missing_ok=True)  # noqa: SLF001
    res = client.get("/api/words/clips/search", params={"word": "apples", "level": "小学"})
    assert res.status_code == 200
    body = res.json()
    assert body["hit"] is True
    clip = body["clip"]
    assert clip["video_id"]
    assert clip["video_url"], "teaching clip relative path should resolve to a stream URL"
    assert (
        "teach_apple_01" in clip["video_url"]
        or "mvp_sample" in clip["video_url"]
        or clip["video_url"].startswith("http")
    )
    assert 5.0 <= float(clip["clip_duration"]) <= 10.0
    assert "apple" in clip["subtitle_context"]["target_word"].lower() or "apple" in clip[
        "subtitle_context"
    ]["target_sentence"].lower()


def test_resolve_video_url_passthrough() -> None:
    assert word_clip_store._resolve_video_url("") == ""  # noqa: SLF001
    assert (
        word_clip_store._resolve_video_url("https://cdn.example/a.mp4")  # noqa: SLF001
        == "https://cdn.example/a.mp4"
    )


def test_search_unknown_no_match() -> None:
    word_clip_store._db_path().unlink(missing_ok=True)  # noqa: SLF001
    res = client.get(
        "/api/words/clips/search",
        params={"word": "xyzzyplugh", "level": "初中"},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["hit"] is False
    assert body["reason_code"] == "NO_MATCH"


def test_search_plural_lemma_hit() -> None:
    word_clip_store._db_path().unlink(missing_ok=True)  # noqa: SLF001
    res = client.get(
        "/api/words/clips/search",
        params={"word": "movies", "level": "初中"},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["hit"] is True
    ctx = body["clip"]["subtitle_context"]
    assert "movie" in ctx["target_word"].lower()


def test_view_requires_auth() -> None:
    res = client.post(
        "/api/words/clips/view",
        json={
            "word": "apple",
            "video_id": "teach_apple_01",
            "clip_start": 5,
            "clip_end": 11,
            "is_complete": True,
        },
    )
    assert res.status_code == 401


def test_search_copyright_blocked() -> None:
    word_clip_store._db_path().unlink(missing_ok=True)  # noqa: SLF001
    res = client.get(
        "/api/words/clips/search",
        params={"word": "xenograft", "level": "雅思"},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["hit"] is False
    assert body["reason_code"] == "COPYRIGHT_BLOCKED"


def test_search_level_mismatch() -> None:
    word_clip_store._db_path().unlink(missing_ok=True)  # noqa: SLF001
    # "opinion" only in 雅思 seed; 小学 soft-group excludes 雅思.
    res = client.get(
        "/api/words/clips/search",
        params={"word": "opinion", "level": "小学"},
    )
    assert res.status_code == 200
    body = res.json()
    assert body["hit"] is False
    assert body["reason_code"] == "LEVEL_MISMATCH"
