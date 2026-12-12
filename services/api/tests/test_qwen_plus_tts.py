import asyncio

import pytest

from app.services import reading_aliyun as tts


def test_plus_voice_routes_before_generic_v31():
    for voice in tts.PLUS_VOICES:
        assert voice in tts.BILINGUAL_VOICES
        assert tts.model_for_voice(voice) == "qwen-audio-3.1-tts-plus"
    assert tts.model_for_voice("longshu_v3.1") == "qwen-audio-3.1-tts-flash"
    assert tts.PERSONA_VOICES["mia"] == "longanfengyue"
    assert tts.PERSONA_VOICES["leo"] == "xunanchuan_v3.1"


def test_qwen_audio_tts_cosyvoice_hard_banned(tmp_path):
    output = tmp_path / "speech.mp3"
    with pytest.raises(RuntimeError, match="cosyvoice_forbidden"):
        asyncio.run(
            tts.QwenAudioTts("test-key").synthesize(
                "Hello.", str(output), voice="xunanchuan_v3.1"
            )
        )
    assert not output.exists()
