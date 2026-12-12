from pathlib import Path

from app.services import reading_voice_settings as rvs


def test_reading_voice_settings_roundtrip(tmp_path, monkeypatch):
    monkeypatch.setattr(rvs.settings, "media_cache_dir", str(tmp_path))
    assert rvs.active_voices() == ["longanfengyue_v3.1", "xunanchuan_v3.1"]

    saved = rvs.save(
        selected=["longze_v3.1", "longanfengyue", "longshu_v3.1", "longze_v3.1"],
        default_female="longanfengyue",
        default_male="longshu_v3.1",
        allowed={
            "longanfengyue",
            "longze_v3.1",
            "longshu_v3.1",
            "libai_v3.1",
        },
    )
    assert saved["selected"] == ["longze_v3.1", "longanfengyue", "longshu_v3.1"]
    assert saved["default_female"] == "longanfengyue"
    assert saved["default_male"] == "longshu_v3.1"
    assert Path(tmp_path, "reading", "voice_settings.json").is_file()
    assert rvs.active_voices() == ["longze_v3.1", "longanfengyue", "longshu_v3.1"]


def test_reading_voice_settings_rejects_empty(tmp_path, monkeypatch):
    monkeypatch.setattr(rvs.settings, "media_cache_dir", str(tmp_path))
    try:
        rvs.save(selected=[], allowed={"longanfengyue"})
        assert False, "expected ValueError"
    except ValueError as exc:
        assert "至少选择" in str(exc)
