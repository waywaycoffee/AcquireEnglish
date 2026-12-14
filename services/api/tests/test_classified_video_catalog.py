from urllib.parse import urlsplit

from app.schemas import DailyFeedItemOut
from app.services.classified_video_catalog import (
    _has_teaching_pip_chrome,
    _is_loose_ready,
    _row_to_feed,
    list_loose_feed_items,
    merge_loose_catalog_into_feed,
)


def test_teaching_pip_chrome_rows_are_not_loose_ready() -> None:
    row = {
        "id": "loose-bili-film-BV1phynYEEBx",
        "source_type": "bilibili",
        "catalog_ready": True,
        "license_status": "cleared",
        "title": "影视合集｜老友记影子跟读",
        "external_id": "BV1phynYEEBx",
    }
    assert _has_teaching_pip_chrome(row) is True
    assert _is_loose_ready(row) is False
    assert all(
        "BV1phynYEEBx" not in (item.bvid or "")
        and "看美剧学" not in (item.title or "")
        for item in list_loose_feed_items()
    )


def test_oss_row_prefers_video_rel_over_youtube_watch_url() -> None:
    item = _row_to_feed(
        {
            "id": "loose-oss-songs-demo",
            "source_type": "oss",
            "catalog_ready": True,
            "title": "Demo song",
            "video_rel": "videos/youtube_songs/demo.mp4",
            "watch_url": "https://www.youtube.com/watch?v=demo",
            "topic": "daily_life",
            "level": "A1",
            "subtitle_en_rel": "videos/youtube_songs/demo.en.srt",
            "subtitle_zh_rel": "videos/youtube_songs/demo.zh.srt",
        }
    )
    assert item is not None
    assert item.source == "authorized"
    assert urlsplit(item.watchUrl).path == "/api/content/media/oss-redirect"
    assert "videos%2Fyoutube_songs%2Fdemo.mp4" in item.watchUrl
    assert item.subtitleEnUrl and "demo.en.srt" in item.subtitleEnUrl
    assert item.subtitleZhUrl and "demo.zh.srt" in item.subtitleZhUrl


def test_loose_catalog_has_interest_topics():
    items = list_loose_feed_items()
    # Seed script must have been run; if empty, skip soft.
    if not items:
        return
    assert len(items) >= 20
    topics = {
        tag
        for item in items
        for tag in item.tags
        if tag
        in {
            "travel",
            "film",
            "gaming",
            "campus",
            "workplace",
            "tech",
            "daily_life",
        }
    }
    assert len(topics) >= 5
    assert all(item.reason == "interest_loose" for item in items)
    assert any(item.source == "authorized" for item in items) or any(
        item.source == "bilibili" for item in items
    )


def test_merge_loose_after_authorized():
    auth = DailyFeedItemOut(
        id="auth-1",
        subtitleEnUrl="https://example.org/auth.en.srt",
        subtitleZhUrl="https://example.org/auth.zh.srt",
        bvid="yt1",
        title="Authorized",
        watchUrl="https://www.youtube.com/watch?v=yt1",
        source="authorized",
        reason="authorized_channel",
        authorId="bob",
        tags=["authorized", "bob"],
    )
    live = DailyFeedItemOut(
        id="bili-BV1xx",
        subtitleEnUrl="https://example.org/live.en.srt",
        subtitleZhUrl="https://example.org/live.zh.srt",
        bvid="BV1xx",
        title="Live hit",
        watchUrl="https://www.bilibili.com/video/BV1xx",
        source="bilibili",
        reason="interest",
    )
    loose = list_loose_feed_items()
    # The loose pool now exceeds a fixed cap; size the limit from the pool so
    # the live hit (which sorts after loose rows) is not truncated.
    merged = merge_loose_catalog_into_feed([auth, live], limit=len(loose) + 100)
    assert merged[0].id == "auth-1"
    if loose:
        # First non-auth should be a loose row when present.
        assert any(item.reason == "interest_loose" for item in merged)
        auth_idx = next(i for i, x in enumerate(merged) if x.id == "auth-1")
        loose_idx = next(
            i for i, x in enumerate(merged) if x.reason == "interest_loose"
        )
        live_idx = next(i for i, x in enumerate(merged) if x.id == "bili-BV1xx")
        assert auth_idx < loose_idx < live_idx


def test_authorized_total_cap_leaves_room_for_loose(monkeypatch):
    """频道条目 + 系列入口合计不超过上限，其余位置留给散片。"""
    from app.services import classified_video_catalog as cat

    def _item(i: int, *, reason: str, source: str = "authorized"):
        return DailyFeedItemOut(
            id=f"{source}-{reason}-{i}",
            bvid=f"BV{i}",
            title=f"row {i}",
            watchUrl=f"https://example.com/{i}",
            source=source,
            reason=reason,
            subtitleEnUrl=f"https://example.com/{i}/en.srt",
            subtitleZhUrl=f"https://example.com/{i}/zh.srt",
        )

    auth = [_item(i, reason="authorized_channel") for i in range(8)]
    hooks = [_item(100 + i, reason="series_hook") for i in range(6)]
    loose = [_item(200 + i, reason="interest_loose", source="bilibili") for i in range(30)]
    monkeypatch.setattr(cat, "list_loose_feed_items", lambda **kw: list(loose))
    monkeypatch.setattr(cat, "list_series_hook_items", lambda **kw: list(hooks))

    merged = cat.merge_loose_catalog_into_feed(
        auth,
        limit=36,
        max_authorized=8,
        max_authorized_total=12,
    )
    authorized_rows = [x for x in merged if x.reason in {"authorized_channel", "series_hook"}]
    assert len(authorized_rows) == 12
    assert any(x.reason == "interest_loose" for x in merged)
    assert len(merged) == 36
