from urllib.parse import parse_qs, urlsplit

from app.schemas import DailyFeedItemOut
from app.services.authorized_channel_videos import (
    list_authorized_feed_items,
    merge_authorized_into_feed,
    oss_redirect_path,
)


def test_authorized_catalog_has_bob_and_volka_cleared():
    items = list_authorized_feed_items()
    assert len(items) == 50  # curated 视频推荐栏 reco50
    channels = {item.authorId for item in items}
    assert "bob" in channels
    assert "volka" in channels
    assert sum(1 for item in items if item.authorId == "bob") == 30
    assert sum(1 for item in items if item.authorId == "volka") == 20
    assert all(item.source == "authorized" for item in items)
    # The curated 50 are mirrored on OSS. Mobile needs an absolute URL.
    assert all(
        urlsplit(item.watchUrl).scheme == "https"
        and urlsplit(item.watchUrl).path == "/api/content/media/oss-redirect"
        for item in items
    )
    assert all(parse_qs(urlsplit(item.watchUrl).query)["rel"][0].endswith(".mp4") for item in items)
    assert all("authorized" in item.tags for item in items)


def test_oss_redirect_path_encodes_rel():
    path = oss_redirect_path("misc/word_clips/samples/bob/0fSCTS6gftw.mp4")
    assert urlsplit(path).path == "/api/content/media/oss-redirect"
    assert parse_qs(urlsplit(path).query) == {"rel": ["misc/word_clips/samples/bob/0fSCTS6gftw.mp4"]}
    assert "0fSCTS6gftw" in path


def test_merge_authorized_prepends_and_dedupes():
    auth = list_authorized_feed_items()
    first = auth[0]
    other = DailyFeedItemOut(
        id="bili-BV1xx",
        bvid="BV1xx",
        title="Other",
        watchUrl="https://www.bilibili.com/video/BV1xx",
        source="bilibili",
        reason="interest",
    )
    dup = DailyFeedItemOut(
        id=first.id,
        bvid=first.bvid,
        title="dup",
        watchUrl=first.watchUrl,
        source="bilibili",
        reason="interest",
    )
    # reco50 alone is 50 items; use a limit above that so non-authorized can appear
    merged = merge_authorized_into_feed([dup, other], limit=60)
    assert merged[0].source == "authorized"
    assert merged[0].id == first.id
    assert sum(1 for item in merged if item.id == first.id) == 1
    assert any(item.id == "bili-BV1xx" for item in merged)
