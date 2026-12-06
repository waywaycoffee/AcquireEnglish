from app.services.drama_highlights import list_clips, oss_redirect_path


def test_drama_highlights_catalog_has_desperate_housewives_pilot_clips():
    clips = list_clips(series_slug="desperate-housewives")
    assert len(clips) == 5
    ids = {c["clip_id"] for c in clips}
    assert "dh-s01e01-pilot-intro" in ids
    assert "dh-s01e02-invite-edie" in ids
    assert "dh-s01e04-huber-pie" in ids
    assert all(c["watch_url"].startswith("/api/content/media/oss-redirect?") for c in clips)
    assert all(c.get("subtitle_en_url", "").startswith("/api/content/media/oss-redirect?") for c in clips)


def test_drama_highlights_catalog_has_friends_pilot_clips():
    clips = list_clips(series_slug="friends")
    assert len(clips) == 5
    ids = {c["clip_id"] for c in clips}
    assert "friends-s01e01-real-world" in ids
    assert all(c["series_slug"] == "friends" for c in clips)


def test_oss_redirect_path_course_highlights():
    path = oss_redirect_path(
        "course/desperate-housewives/hl/dh-s01e01-pilot-intro/video.mp4"
    )
    assert path.startswith("/api/content/media/oss-redirect?rel=")
    assert "dh-s01e01-pilot-intro" in path