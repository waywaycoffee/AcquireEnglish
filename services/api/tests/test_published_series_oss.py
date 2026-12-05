from app.services.published_series import (
    oss_video_url_for_episode,
    published_episode_video_relative,
    public_series_course_id,
)


def test_public_series_course_id() -> None:
    assert public_series_course_id("Minecraft-Easy-English") == (
        "public-series-minecraft-easy-english"
    )


def test_published_episode_video_relative() -> None:
    assert (
        published_episode_video_relative("minecraft-easy-english", 1)
        == "course/minecraft-easy-english/01/video.mp4"
    )
    assert (
        published_episode_video_relative("minecraft-easy-english", 49)
        == "course/minecraft-easy-english/49/video.mp4"
    )


def test_oss_video_url_missing(monkeypatch) -> None:
    from app.services import oss_storage

    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: None)
    assert oss_video_url_for_episode("minecraft-easy-english", 1) is None


def test_oss_video_url_present(monkeypatch) -> None:
    from app.services import oss_storage

    monkeypatch.setattr(oss_storage, "object_content_length", lambda _rel: 123)
    monkeypatch.setattr(
        oss_storage,
        "public_url_for_relative",
        lambda rel: f"https://oss.example/{rel}",
    )
    url = oss_video_url_for_episode("minecraft-easy-english", 7)
    assert url == "https://oss.example/course/minecraft-easy-english/07/video.mp4"
