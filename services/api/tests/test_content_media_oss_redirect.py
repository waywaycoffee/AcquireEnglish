import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

from app.main import app
from app.routers import content_media as content_media_router
from app.routers.content_media import _safe_oss_relative
from app.services import oss_storage


@pytest.mark.parametrize(
    "rel",
    [
        "reading/see_talk/001/video.mp4",
        "reading/see_talk/001/video.en.srt",
        "course/minecraft-easy-english/ep01/video.mp4",
        "course/desperate-housewives/hl/dh-s01e01-pilot-intro/kp.json",
        "misc/word_clips/samples/bob/0fSCTS6gftw.mp4",
        "subtitles/bilibili/BV1phynYEEBx/en.srt",
        "covers/bilibili/BV1phynYEEBx.jpg",
        "videos/youtube_songs/16LdAdVN0q0.mp4",
    ],
)
def test_safe_oss_relative_allows_published_media(rel: str) -> None:
    assert _safe_oss_relative(rel) == rel


@pytest.mark.parametrize(
    "rel",
    [
        "reading/../secrets/.env",
        "jobs/shared_subtitles.sqlite3",
        "reading/jobs/queue.sqlite3",
        "private/user/123/video.mp4",
        "",
    ],
)
def test_safe_oss_relative_rejects_other_paths(rel: str) -> None:
    with pytest.raises(HTTPException):
        _safe_oss_relative(rel)


def test_oss_redirect_head_returns_metadata_not_signed_location(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """media_kit HEADs first; video GET must stream (not 302 to GET-signed URL)."""
    rel = "reading/see_talk/001/video.mp4"
    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: 1_048_576)
    monkeypatch.setattr(
        oss_storage,
        "public_url_for_relative",
        lambda _rel: "https://example.invalid/signed-get-only",
    )

    class _FakeStream:
        def __iter__(self):
            yield b"abcdefghij"

    monkeypatch.setattr(
        oss_storage,
        "open_object_stream",
        lambda _rel, byte_start=None, byte_end=None: _FakeStream(),
    )
    client = TestClient(app)
    head = client.head(f"/api/content/media/oss-redirect?rel={rel}")
    assert head.status_code == 200
    assert head.headers.get("content-type", "").startswith("video/")
    assert head.headers.get("content-length") == "1048576"
    assert head.headers.get("accept-ranges") == "bytes"
    assert "location" not in {k.lower() for k in head.headers.keys()}

    monkeypatch.setattr(oss_storage, "object_exists", lambda _rel: True)
    get = client.get(f"/api/content/media/oss-redirect?rel={rel}", follow_redirects=False)
    assert get.status_code == 200
    assert get.headers.get("accept-ranges") == "bytes"
    assert get.headers.get("content-length") == "1048576"
    assert "location" not in {k.lower() for k in get.headers.keys()}
    assert get.content == b"abcdefghij"

    ranged = client.get(
        f"/api/content/media/oss-redirect?rel={rel}",
        headers={"Range": "bytes=0-3"},
        follow_redirects=False,
    )
    assert ranged.status_code == 206
    assert ranged.headers.get("content-range") == "bytes 0-3/1048576"
    assert ranged.headers.get("content-length") == "4"


def test_oss_redirect_still_302_for_softsub_assets(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    rel = "reading/see_talk/001/video.en.srt"
    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_exists", lambda _rel: True)
    monkeypatch.setattr(
        oss_storage,
        "public_url_for_relative",
        lambda _rel: "https://example.invalid/signed-srt",
    )
    client = TestClient(app)
    get = client.get(f"/api/content/media/oss-redirect?rel={rel}", follow_redirects=False)
    assert get.status_code == 302
    assert get.headers.get("location") == "https://example.invalid/signed-srt"


def test_oss_redirect_streams_cover_images_not_302(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Cover tiles use NetworkImage; 302→signed OSS breaks HEAD/force-download."""
    rel = "covers/oss/oss-bob-0DSc4v57rb0.jpg"
    jpeg = b"\xff\xd8\xff\xd9"

    class _FakeStream:
        def __iter__(self):
            yield jpeg

    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: len(jpeg))
    monkeypatch.setattr(
        oss_storage,
        "open_object_stream",
        lambda _rel, byte_start=None, byte_end=None: _FakeStream(),
    )
    monkeypatch.setattr(
        oss_storage,
        "public_url_for_relative",
        lambda _rel: "https://example.invalid/signed-cover",
    )
    client = TestClient(app)
    get = client.get(f"/api/content/media/oss-redirect?rel={rel}", follow_redirects=False)
    assert get.status_code == 200
    assert get.headers.get("content-type", "").startswith("image/")
    assert "location" not in {k.lower() for k in get.headers.keys()}
    assert get.content == jpeg


def test_oss_path_head_matches_query_form(monkeypatch: pytest.MonkeyPatch) -> None:
    rel = "misc/word_clips/samples/bob/0fSCTS6gftw.mp4"
    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: 2048)
    client = TestClient(app)
    head = client.head(f"/api/content/media/oss/{rel}")
    assert head.status_code == 200
    assert head.headers.get("content-length") == "2048"


def test_head_oss_metadata_404_when_missing(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: None)
    content_media_router._LENGTH_CACHE.clear()
    with pytest.raises(HTTPException) as exc:
        content_media_router._head_oss_metadata("reading/see_talk/001/video.mp4")
    assert exc.value.status_code == 404


def test_oss_account_error_is_503_not_500(monkeypatch: pytest.MonkeyPatch) -> None:
    """403 UserDisable（账号被临时限制）不能伪装成 500，也不能被缓存成"不存在"。"""
    rel = "subtitles/bilibili/BV1EX4Y1T7VT/zh.srt"
    content_media_router._EXISTS_CACHE.clear()

    def _boom(_rel: str) -> bool:
        raise oss_storage.OssTemporarilyUnavailable("403 UserDisable")

    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_exists", _boom)
    client = TestClient(app)
    res = client.get(f"/api/content/media/oss-redirect?rel={rel}", follow_redirects=False)
    assert res.status_code == 503
    assert rel not in content_media_router._EXISTS_CACHE


def test_cached_exists_remembers_missing_object(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """A confirmed-missing rel must not hit OSS again on every request."""
    content_media_router._EXISTS_CACHE.clear()
    calls = {"n": 0}

    def _fake_exists(_rel: str) -> bool:
        calls["n"] += 1
        return False

    monkeypatch.setattr(oss_storage, "object_exists", _fake_exists)
    rel = "subtitles/bilibili/BVNOPE000/en.srt"
    assert content_media_router._cached_exists(rel) is False
    assert content_media_router._cached_exists(rel) is False
    assert calls["n"] == 1
