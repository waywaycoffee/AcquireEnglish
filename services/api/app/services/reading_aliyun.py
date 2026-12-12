"""Reading adapter of tools/oral_coach/app/providers/qwen_audio_tts.py.
Uses the same published voice IDs; no provider substitution or fallback.
"""
from __future__ import annotations

import asyncio
import json
from pathlib import Path
from uuid import uuid4


MODEL = 'qwen-audio-3.0-tts-flash'
MODEL_PLUS = 'qwen-audio-3.0-tts-plus'
MODEL_V31 = 'qwen-audio-3.1-tts-flash'
MODEL_V31_PLUS = 'qwen-audio-3.1-tts-plus'
PLUS_VOICES = frozenset({
    'longanfengyue_v3.1', 'longanlingxin_v3.1',
    'longanhuan_v3.1', 'xunanchuan_v3.1',
})
ENDPOINT = 'wss://dashscope.aliyuncs.com/api-ws/v1/inference'
VOICE_PREFIX = MODEL + '-loong'
VOICES = frozenset(VOICE_PREFIX + name for name in (
    'olivialin',
    'lunawang',
    'alexanderhu',
    'norahu',
    'adriangao',
    'jameszhao',
    'ryanma',
    'ivyhu',
))
# CosyVoice bilingual ids. v3.1 voices need MODEL_V31; longanlufeng needs MODEL_PLUS.
BILINGUAL_VOICES = PLUS_VOICES | frozenset({
    'longanfengyue',
    'longanxiaoxin',
    'longanlingxi',
    'longanlufeng',
    'longanyang_v3.1',
    'longshu_v3.1',
    'longxiaocheng_v3.1',
    'longsanshu_v3.1',
    'longze_v3.1',
    'libai_v3.1',
    'longanhuan_v3.6',
    'longpaopao_v3.6',
    'longjielidou_v3.6',
    'longhuohuo_v3.6',
    'longchuanshu_v3.6',
})
PERSONA_VOICES = {
    # Prefer CosyVoice longanfengyue (warm bilingual) over v3.1 — matches
    # the selected Chinese companion timbre closer to English bilingual feel.
    'mia': 'longanfengyue',
    'leo': 'xunanchuan_v3.1',
    'emma': VOICE_PREFIX + 'norahu',
    'arun': VOICE_PREFIX + 'adriangao',
    'olivia': 'longanfengyue',
    'luna': 'longanxiaoxin',
    'nora': 'longanlingxi',
    'ivy': 'longanhuan_v3.6',
    'alexander': 'longxiaocheng_v3.1',
    'adrian': 'longsanshu_v3.1',
    'james': 'libai_v3.1',
    'ryan': 'longze_v3.1',
    'finley': 'longjielidou_v3.6',
    'miles': 'longhuohuo_v3.6',
    'ruby': 'longanxiaoxin',
    'sophie': 'longanlingxi',
}


def model_for_voice(voice: str) -> str:
    """DashScope rejects cross-model voice ids; route each speaker to its model."""
    name = (voice or '').strip()
    if name in PLUS_VOICES:
        return MODEL_V31_PLUS
    if name.endswith('_v3.1') or name.endswith('v3.1'):
        return MODEL_V31
    if name == 'longanlufeng':
        return MODEL_PLUS
    return MODEL


class QwenAudioTts:
    name = 'qwen-audio'

    def __init__(self, api_key: str) -> None:
        if not api_key:
            raise RuntimeError('DASHSCOPE_API_KEY is required for qwen-audio TTS.')
        self.api_key = api_key

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> str:
        raise RuntimeError(
            'cosyvoice_forbidden: DashScope CosyVoice is disabled. '
            'Use RTX 5060 Ti Qwen3-TTS (tools/reading/tts_worker.py).'
        )
