from app.services.video_taxonomy import load_video_taxonomy


def test_video_taxonomy_has_five_channels():
    data = load_video_taxonomy(force_reload=True)
    assert data.get("version")
    channels = data.get("channels") or []
    ids = {c.get("id") for c in channels if isinstance(c, dict)}
    assert {"today", "learn", "follow", "interest", "recommend"} <= ids
    series = data.get("series") or []
    assert any(s.get("id") == "bob" for s in series if isinstance(s, dict))
