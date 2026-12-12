from pathlib import Path

from app.services import compute_routing as cr


def test_compute_routing_default_keeps_prod_image(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    cfg = cr.load()
    assert cfg["tts_batch"] == "local_gpu"
    assert cfg["image_batch"] == "ark"
    assert cr.ecs_tts_drain_allowed() is False
    assert cr.cloud_tts_rpc_allowed() is False
    assert cr.cloud_image_allowed() is True
    assert cr.cloud_asr_online_allowed() is True


def test_compute_routing_one_click_local_gpu(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    saved = cr.save(preset="local_gpu_first", updated_by="test")
    assert saved["preset"] == "local_gpu_first"
    assert saved["image_batch"] == "local_gpu"
    assert cr.cloud_image_allowed() is False
    assert cr.ecs_tts_drain_allowed() is False


def test_compute_routing_one_click_cloud(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    saved = cr.save(preset="cloud_bailian", updated_by="test")
    assert saved["preset"] == "cloud_bailian"
    assert saved["tts_batch"] == "dashscope"
    assert saved["image_batch"] == "ark"
    assert Path(tmp_path, "misc", "compute_routing.json").is_file()
    assert cr.ecs_tts_drain_allowed() is True
    assert cr.cloud_tts_rpc_allowed() is True
    assert cr.cloud_image_allowed() is True


def test_compute_routing_custom_snap_to_preset(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    cr.save(
        tts_batch="local_gpu",
        tts_online="dashscope",
        image_batch="local_gpu",
        asr_batch="local_gpu",
        asr_online="dashscope",
    )
    assert cr.load()["preset"] == "local_gpu_first"


def test_compute_routing_env_fallback_before_file(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    monkeypatch.setenv("READING_ALLOW_ECS_TTS_DRAIN", "1")
    monkeypatch.setenv("READING_ALLOW_CLOUD_TTS", "1")
    assert not (tmp_path / "misc" / "compute_routing.json").exists()
    assert cr.ecs_tts_drain_allowed() is True
    assert cr.cloud_tts_rpc_allowed() is True
    cr.save(preset="local_gpu_first")
    assert cr.ecs_tts_drain_allowed() is False
