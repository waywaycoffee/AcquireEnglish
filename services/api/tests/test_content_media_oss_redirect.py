import pytest
from fastapi import HTTPException

from app.routers.content_media import _safe_oss_relative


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
