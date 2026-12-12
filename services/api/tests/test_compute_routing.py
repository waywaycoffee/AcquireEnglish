from pathlib import Path

from app.services import compute_routing as cr


def test_compute_routing_default_local_gpu_no_cosyvoice(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    cfg = cr.load()
    assert cfg["tts_batch"] == "local_gpu"
    assert cfg["tts_online"] == "local_gpu"
    assert cfg["image_batch"] == "local_gpu"
    assert cr.ecs_tts_drain_allowed() is False
    assert cr.cloud_tts_rpc_allowed() is False
    assert cr.cosyvoice_forbidden() is True
    assert cr.cloud_image_allowed() is False


def test_compute_routing_one_click_local_gpu(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    saved = cr.save(preset="local_gpu_first", updated_by="test")
    assert saved["preset"] == "local_gpu_first"
    assert saved["image_batch"] == "local_gpu"
    assert saved["tts_batch"] == "local_gpu"
    assert cr.cloud_image_allowed() is False
    assert cr.ecs_tts_drain_allowed() is False


def test_compute_routing_cloud_preset_cannot_enable_cosyvoice_tts(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    saved = cr.save(preset="cloud_bailian", updated_by="test")
    assert saved["tts_batch"] == "local_gpu"
    assert saved["tts_online"] == "local_gpu"
    assert Path(tmp_path, "misc", "compute_routing.json").is_file()
    assert cr.ecs_tts_drain_allowed() is False
    assert cr.cloud_tts_rpc_allowed() is False


def test_compute_routing_rejects_persisted_dashscope_tts(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    path = tmp_path / "misc"
    path.mkdir(parents=True, exist_ok=True)
    (path / "compute_routing.json").write_text(
        '{"preset":"custom","tts_batch":"dashscope","tts_online":"dashscope",'
        '"image_batch":"ark","asr_batch":"local_gpu","asr_online":"dashscope"}',
        encoding="utf-8",
    )
    cfg = cr.load()
    assert cfg["tts_batch"] == "local_gpu"
    assert cfg["tts_online"] == "local_gpu"
    assert cr.ecs_tts_drain_allowed() is False


def test_compute_routing_env_cannot_reopen_cosyvoice_drain(tmp_path, monkeypatch):
    monkeypatch.setattr(
        "app.services.content_media.settings.media_cache_dir", str(tmp_path)
    )
    monkeypatch.setattr(cr.settings, "media_cache_dir", str(tmp_path))
    monkeypatch.setenv("READING_ALLOW_ECS_TTS_DRAIN", "1")
    monkeypatch.setenv("READING_ALLOW_CLOUD_TTS", "1")
    assert cr.ecs_tts_drain_allowed() is False
    assert cr.cloud_tts_rpc_allowed() is False
