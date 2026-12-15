import asyncio
import sys
from types import SimpleNamespace
from app.providers.qwen_audio_tts import PERSONA_VOICES, resolve_persona_speaker
from app.providers.tts import EdgeTts, MockTts, _edge_voice_for, choose_coach_speaker


def test_mock_accepts_pipeline_keywords(tmp_path):
    result = asyncio.run(MockTts().synthesize('Hello', str(tmp_path / 'audio.wav'), voice='en-US-JennyNeural', digital_human_id='mia', language='en'))
    assert result.provider == 'mock' and (tmp_path / 'audio.wav').exists()


def test_edge_uses_explicit_voice_and_accepts_character(monkeypatch, tmp_path):
    calls = []
    class Communicate:
        def __init__(self, text, voice): calls.append((text, voice))
        async def save(self, path): pass
    monkeypatch.setitem(sys.modules, 'edge_tts', SimpleNamespace(Communicate=Communicate))
    result = asyncio.run(EdgeTts().synthesize('Hello', str(tmp_path / 'audio.mp3'), voice='en-US-GuyNeural', digital_human_id='mia', language='en'))
    assert calls == [('Hello', 'en-US-GuyNeural')]
    assert result.mime == 'audio/mpeg'


def test_resolve_persona_speaker_follows_selected_avatar():
    assert resolve_persona_speaker(voice='', digital_human_id='leo') == PERSONA_VOICES['leo']
    assert resolve_persona_speaker(voice='', digital_human_id='emma') == PERSONA_VOICES['emma']
    assert resolve_persona_speaker(voice='longshu_v3.1', digital_human_id='mia') == 'longshu_v3.1'
    assert resolve_persona_speaker(voice='', digital_human_id='leo') != PERSONA_VOICES['mia']


def test_chinese_line_keeps_one_bilingual_speaker_for_english_only_personas():
    provider, speaker = choose_coach_speaker(
        voice='qwen-audio-3.0-tts-flash-loongnorahu',
        digital_human_id='emma',
        language='zh',
    )
    assert provider == 'qwen'
    assert speaker == 'longanfengyue'
    provider, speaker = choose_coach_speaker(
        voice='qwen-audio-3.0-tts-flash-loongnorahu',
        digital_human_id='emma',
        language='en',
    )
    assert provider == 'qwen'
    assert speaker == 'qwen-audio-3.0-tts-flash-loongnorahu'


def test_edge_fallback_uses_catalog_voice_per_persona(monkeypatch, tmp_path):
    calls = []
    class Communicate:
        def __init__(self, text, voice): calls.append(voice)
        async def save(self, path): pass
    monkeypatch.setitem(sys.modules, 'edge_tts', SimpleNamespace(Communicate=Communicate))
    asyncio.run(EdgeTts().synthesize('Hi', str(tmp_path / 'e.mp3'), voice='longanfengyue', digital_human_id='emma', language='en'))
    assert calls[-1] == 'en-US-JennyNeural'
    assert _edge_voice_for(voice=None, digital_human_id='leo', language='en') == 'en-US-GuyNeural'
    assert _edge_voice_for(voice=None, digital_human_id='arun', language='en') == 'en-IN-PrabhatNeural'


def test_mia_default_matches_preview_and_avoids_old_cache():
    import hashlib
    from app.pipeline import OralCoachPipeline
    assert resolve_persona_speaker(voice='', digital_human_id='mia') == 'longanfengyue_v3.1'
    old = hashlib.sha256(b'mia|longanfengyue|en|Hello').hexdigest()[:40]
    key = OralCoachPipeline._tts_cache_key(
        'Hello', digital_human_id='mia', tts_voice='longanfengyue', language='en',
    )
    assert key != old


def test_mia_does_not_change_speakers_when_cloud_fails(tmp_path):
    import pytest
    from unittest.mock import AsyncMock
    from app.providers.tts import CoachTts
    cloud, edge = AsyncMock(), AsyncMock()
    cloud.synthesize.side_effect = TimeoutError()
    with pytest.raises(TimeoutError):
        asyncio.run(CoachTts(cloud, edge).synthesize(
            'Hello', str(tmp_path / 'mia.mp3'), voice='longanfengyue',
            digital_human_id='mia', language='en',
        ))
    edge.synthesize.assert_not_awaited()
