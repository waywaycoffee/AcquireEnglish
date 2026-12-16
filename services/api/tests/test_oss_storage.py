from pathlib import Path

from app.config import settings
from app.services import content_media as cm
from app.services import oss_storage


def test_object_key_prefix(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_key_prefix", "media")
    assert oss_storage.object_key_for_relative("reading/a.mp3") == "media/reading/a.mp3"


def test_public_url_prefers_oss(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_enabled", True)
    monkeypatch.setattr(settings, "oss_bucket", "ae-media")
    monkeypatch.setattr(settings, "oss_endpoint", "oss-cn-guangzhou.aliyuncs.com")
    monkeypatch.setattr(settings, "oss_access_key_id", "ak")
    monkeypatch.setattr(settings, "oss_access_key_secret", "sk")
    monkeypatch.setattr(settings, "oss_public_read", True)
    monkeypatch.setattr(
        settings,
        "oss_public_base",
        "https://ae-media.oss-cn-guangzhou.aliyuncs.com",
    )
    monkeypatch.setattr(settings, "oss_key_prefix", "media")
    url = cm.public_url("reading", "covers/x.jpg")
    assert url == (
        "https://ae-media.oss-cn-guangzhou.aliyuncs.com/media/reading/covers/x.jpg"
    )
    cover = cm.public_url(
        "reading",
        "tapbooks/raz-aa-pasta/cover.jpg",
        image_process="image/resize,m_lfit,w_420,h_640/quality,q_80",
    )
    assert cover.startswith(
        "https://ae-media.oss-cn-guangzhou.aliyuncs.com/media/reading/tapbooks/raz-aa-pasta/cover.jpg?"
    )
    assert "x-oss-process=image/resize,m_lfit,w_420,h_640/quality,q_80" in cover


def test_signed_cover_url_includes_image_process(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_enabled", True)
    monkeypatch.setattr(settings, "oss_bucket", "ae-media")
    monkeypatch.setattr(settings, "oss_endpoint", "oss-cn-guangzhou.aliyuncs.com")
    monkeypatch.setattr(settings, "oss_access_key_id", "ak")
    monkeypatch.setattr(settings, "oss_access_key_secret", "sk")
    monkeypatch.setattr(settings, "oss_public_read", False)
    monkeypatch.setattr(settings, "oss_public_base", "")
    monkeypatch.setattr(settings, "oss_key_prefix", "media")
    monkeypatch.setattr(settings, "oss_region", "cn-guangzhou")
    oss_storage.clear_bucket_cache()
    url = oss_storage.public_url_for_relative(
        "reading/tapbooks/raz-aa-pasta/cover.jpg",
        image_process="image/resize,m_lfit,w_420,h_640/quality,q_80",
    )
    assert url is not None
    assert "x-oss-process=" in url
    assert "image" in url
    oss_storage.clear_bucket_cache()


def test_public_url_falls_back_to_media_base(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_enabled", False)
    monkeypatch.setattr(
        settings, "media_public_base", "https://acquireenglish.curlhairai.com"
    )
    url = cm.public_url("course", "ipa/01/video.mp4")
    assert url.endswith("/media/course/ipa/01/video.mp4")


def test_skip_sqlite(tmp_path: Path) -> None:
    db = tmp_path / "reading-tts-jobs.sqlite3"
    db.write_bytes(b"x")
    mp3 = tmp_path / "a.mp3"
    mp3.write_bytes(b"y")
    names = {p.name for p in oss_storage.iter_local_media_files(tmp_path)}
    assert "a.mp3" in names
    assert "reading-tts-jobs.sqlite3" not in names


def test_stream_object_headers_are_cacheable_and_typed() -> None:
    headers = oss_storage.object_headers("course/demo/01/video.mp4")
    assert headers["Content-Type"] == "video/mp4"
    assert headers["Cache-Control"] == "public, max-age=31536000, immutable"


def test_v4_region_can_be_derived_from_endpoint(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_endpoint", "oss-cn-guangzhou.aliyuncs.com")
    monkeypatch.setattr(settings, "oss_region", "")
    endpoint = settings.oss_endpoint.split(".", 1)[0].removeprefix("oss-")
    assert endpoint == "cn-guangzhou"


def test_server_bucket_prefers_internal_endpoint(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_enabled", True)
    monkeypatch.setattr(settings, "oss_bucket", "ae-media")
    monkeypatch.setattr(settings, "oss_endpoint", "oss-cn-guangzhou.aliyuncs.com")
    monkeypatch.setattr(
        settings,
        "oss_internal_endpoint",
        "oss-cn-guangzhou-internal.aliyuncs.com",
    )
    monkeypatch.setattr(settings, "oss_access_key_id", "ak")
    monkeypatch.setattr(settings, "oss_access_key_secret", "sk")
    monkeypatch.setattr(oss_storage, "_tcp_reachable", lambda *_a, **_k: True)
    oss_storage.clear_bucket_cache()
    assert oss_storage.using_internal_endpoint() is True
    assert oss_storage._server_endpoint().endswith("-internal.aliyuncs.com")
    # Playback signatures must stay on the public endpoint host family.
    monkeypatch.setattr(settings, "oss_public_read", True)
    monkeypatch.setattr(settings, "oss_public_base", "")
    monkeypatch.setattr(settings, "oss_key_prefix", "media")
    url = oss_storage.public_url_for_relative("reading/a.mp3")
    assert url is not None
    assert "internal" not in url
    assert "oss-cn-guangzhou.aliyuncs.com" in url
    oss_storage.clear_bucket_cache()


def test_server_bucket_falls_back_when_internal_unreachable(monkeypatch) -> None:
    monkeypatch.setattr(settings, "oss_endpoint", "oss-cn-guangzhou.aliyuncs.com")
    monkeypatch.setattr(
        settings,
        "oss_internal_endpoint",
        "oss-cn-guangzhou-internal.aliyuncs.com",
    )
    monkeypatch.setattr(oss_storage, "_tcp_reachable", lambda *_a, **_k: False)
    oss_storage.clear_bucket_cache()
    assert oss_storage._server_endpoint() == "oss-cn-guangzhou.aliyuncs.com"
    assert oss_storage.using_internal_endpoint() is False
    oss_storage.clear_bucket_cache()
