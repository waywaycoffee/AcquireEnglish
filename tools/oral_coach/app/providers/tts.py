from __future__ import annotations

import logging
import wave
from pathlib import Path

from ..config import Settings
from .base import TtsResult
from .qwen_audio_tts import BILINGUAL_VOICES, PERSONA_VOICES, VOICES, QwenAudioTts

logger = logging.getLogger(__name__)


def _write_silent_wav(path: str, seconds: float = 0.6) -> None:
    rate = 16000
    frames = int(rate * seconds)
    with wave.open(path, 'wb') as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(rate)
        wav.writeframes(b'\x00\x00' * frames)


class MockTts:
    name = 'mock'

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        Path(out_path).parent.mkdir(parents=True, exist_ok=True)
        # Duration scales mildly with text length so UI can show a cue.
        seconds = min(4.0, 0.35 + 0.04 * max(1, len(text.split())))
        _write_silent_wav(out_path, seconds=seconds)
        return TtsResult(audio_path=out_path, provider=self.name)


class EdgeTts:
    name = 'edge'

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        try:
            import edge_tts  # type: ignore
        except ImportError as exc:
            raise RuntimeError('pip install edge-tts, or set TTS_PROVIDER=mock.') from exc
        # Prefer the selected avatar's Edge Neural id over Jenny/global defaults.
        chosen = (voice or '').strip()
        if not chosen or _is_cloud_voice(chosen):
            chosen = _edge_voice_for(
                voice=voice,
                digital_human_id=digital_human_id,
                language=language,
            )
        communicate = edge_tts.Communicate(text, chosen)
        await communicate.save(out_path)
        return TtsResult(audio_path=out_path, provider=self.name, mime='audio/mpeg')


class XttsTts:
    name = 'xtts'

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        raise RuntimeError(
            'XTTS scaffold: point to your Coqui XTTS server / local API, then implement synthesize().'
        )


class FishSpeechTts:
    name = 'fishspeech'

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        raise RuntimeError(
            'FishSpeech scaffold: call your FishSpeech HTTP endpoint here.'
        )


_MALE_PERSONAS = frozenset({
    'leo', 'arun', 'alexander', 'adrian', 'james', 'ryan', 'finley', 'miles',
})

# Must stay in sync with apps/mobile/.../digital_human_catalog.dart edgeVoiceEn/Zh.
# Never collapse every female→Aria / male→Guy: that erases the selected avatar.
_PERSONA_EDGE_VOICES: dict[str, tuple[str, str]] = {
    # id: (en, zh)
    'mia': ('en-US-AriaNeural', 'zh-CN-XiaoxiaoNeural'),
    'leo': ('en-US-GuyNeural', 'zh-CN-YunxiNeural'),
    'emma': ('en-US-JennyNeural', 'zh-CN-XiaoyiNeural'),
    'arun': ('en-IN-PrabhatNeural', 'zh-CN-YunjianNeural'),
    'olivia': ('en-US-AriaNeural', 'zh-CN-XiaoxiaoNeural'),
    'luna': ('en-US-AriaNeural', 'zh-CN-XiaoxiaoNeural'),
    'nora': ('en-US-AriaNeural', 'zh-CN-XiaoxiaoNeural'),
    'ivy': ('en-US-AriaNeural', 'zh-CN-XiaoxiaoNeural'),
    'alexander': ('en-US-GuyNeural', 'zh-CN-YunxiNeural'),
    'adrian': ('en-US-GuyNeural', 'zh-CN-YunxiNeural'),
    'james': ('en-US-GuyNeural', 'zh-CN-YunxiNeural'),
    'ryan': ('en-US-GuyNeural', 'zh-CN-YunxiNeural'),
    'finley': ('en-US-ChristopherNeural', 'zh-CN-YunxiNeural'),
    'miles': ('en-US-ChristopherNeural', 'zh-CN-YunxiNeural'),
    'ruby': ('en-US-AnaNeural', 'zh-CN-XiaoxiaoNeural'),
    'sophie': ('en-US-AnaNeural', 'zh-CN-XiaoxiaoNeural'),
}


def _is_cloud_voice(voice: str | None) -> bool:
    name = (voice or '').strip().lower()
    if not name:
        return False
    if name in VOICES or name in BILINGUAL_VOICES:
        return True
    # CosyVoice / Qwen ids must never be forwarded to edge-tts unchanged.
    return name.startswith('long') or name.startswith('qwen-') or '-loong' in name


def bilingual_speaker_for(digital_human_id: str | None) -> str:
    """One Mandarin+English speaker when the catalog voice is English-only.

    Edge zh/en neural pairs (Xiaoyi then Jenny) change timbre inside a mixed
    sentence. CosyVoice bilingual ids keep the same person.
    """
    persona = (digital_human_id or '').strip().lower()
    mapped = PERSONA_VOICES.get(persona, '')
    if mapped in BILINGUAL_VOICES:
        return mapped
    if persona in {'ruby', 'sophie'}:
        return 'longpaopao_v3.6'
    if persona in _MALE_PERSONAS or persona == 'arun':
        return 'longshu_v3.1'
    return 'longanfengyue'


def choose_coach_speaker(*, voice: str | None, digital_human_id: str | None, language: str | None) -> tuple[str, str]:
    """Return ('qwen'|'edge', voice id) for a single utterance."""
    voice_name = (voice or '').strip()
    chinese = (language or '').lower().startswith('zh')
    if chinese and voice_name in VOICES:
        return 'qwen', bilingual_speaker_for(digital_human_id)
    if chinese and _is_edge_voice(voice_name) and not _is_cloud_voice(voice_name):
        return 'edge', voice_name or _edge_voice_for(
            voice=voice, digital_human_id=digital_human_id, language=language,
        )
    if _is_edge_voice(voice_name) and not _is_cloud_voice(voice_name):
        return 'edge', voice_name
    return 'qwen', voice_name


def _edge_voice_for(*, voice: str | None, digital_human_id: str | None, language: str | None) -> str:
    """Edge Neural fallback for the *selected* digital-human, not a global default."""
    chinese = (language or '').lower().startswith('zh')
    persona = (digital_human_id or '').strip().lower()
    pair = _PERSONA_EDGE_VOICES.get(persona)
    if pair:
        return pair[1] if chinese else pair[0]
    male = persona in _MALE_PERSONAS
    if chinese:
        return 'zh-CN-YunxiNeural' if male else 'zh-CN-XiaoxiaoNeural'
    return 'en-US-GuyNeural' if male else 'en-US-AriaNeural'


def _is_edge_voice(voice: str | None) -> bool:
    name = (voice or '').strip()
    if not name:
        return False
    lower = name.lower()
    return lower.endswith('neural') or lower.startswith('zh-') or lower.startswith('en-')


class CoachTts:
    def __init__(self, english: QwenAudioTts, edge: EdgeTts) -> None:
        self.english = english
        self.edge = edge

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        options = dict(voice=voice, digital_human_id=digital_human_id, language=language)
        provider, speaker = choose_coach_speaker(
            voice=voice, digital_human_id=digital_human_id, language=language,
        )
        if speaker:
            options['voice'] = speaker
        if provider == 'edge':
            return await self.edge.synthesize(text, out_path, **options)
        # Prefer Qwen: unknown ids are remapped to the persona default.
        try:
            return await self.english.synthesize(text, out_path, **options)
        except Exception as exc:
            if voice or (digital_human_id or '').strip().lower() == 'mia':
                # Don't cache a different speaker under the requested Mia voice.
                raise
            logger.warning('Coach TTS fell back to Edge (%s)', type(exc).__name__)
        if _is_cloud_voice(voice):
            options['voice'] = _edge_voice_for(
                voice=voice,
                digital_human_id=digital_human_id,
                language=language,
            )
        return await self.edge.synthesize(text, out_path, **options)


def build_tts(settings: Settings):
    name = settings.tts_provider
    if name == 'qwen-audio':
        return CoachTts(QwenAudioTts(settings.dashscope_api_key), EdgeTts())
    if name == 'edge':
        return EdgeTts()
    if name == 'xtts':
        return XttsTts()
    if name == 'fishspeech':
        return FishSpeechTts()
    return MockTts()
