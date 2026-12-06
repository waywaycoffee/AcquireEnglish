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
    """media_kit HEADs first; do not 302 to a GET-only signed URL."""
    rel = "reading/see_talk/001/video.mp4"
    monkeypatch.setattr(oss_storage, "oss_configured", lambda: True)
    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: 1_048_576)
    monkeypatch.setattr(
        oss_storage,
        "public_url_for_relative",
        lambda _rel: "https://example.invalid/signed-get-only",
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
    assert get.status_code == 302
    assert get.headers.get("location") == "https://example.invalid/signed-get-only"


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
    with pytest.raises(HTTPException) as exc:
        content_media_router._head_oss_metadata("reading/see_talk/001/video.mp4")
    assert exc.value.status_code == 404
