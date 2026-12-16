"""Alibaba Cloud Model Studio speech synthesis for coach replies."""
from __future__ import annotations

import asyncio
import json
from pathlib import Path
from uuid import uuid4

from ..provider_usage import record_oral_usage
from .base import TtsResult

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
    'mia': 'longanfengyue_v3.1',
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

_MALE_PERSONAS = frozenset({
    'leo', 'arun', 'alexander', 'adrian', 'james', 'ryan', 'finley', 'miles',
})


def resolve_persona_speaker(*, voice: str | None, digital_human_id: str | None) -> str:
    """Bind TTS to the selected digital-human; never silently force Mia.

    Prefer an explicit cloud voice id when valid; otherwise map persona id →
    catalog recommended voice. Unknown personas fall back by gender, not to Mia.
    """
    name = (voice or '').strip()
    if name in VOICES or name in BILINGUAL_VOICES:
        return name
    persona = (digital_human_id or '').strip().lower()
    if persona in PERSONA_VOICES:
        return PERSONA_VOICES[persona]
    if persona in _MALE_PERSONAS:
        return 'longshu_v3.1'
    # Only when both voice and persona are missing/unknown.
    return PERSONA_VOICES['mia']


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

    async def synthesize(self, text: str, out_path: str, *, voice: str | None = None, digital_human_id: str | None = None, language: str | None = None) -> TtsResult:
        from websockets.asyncio.client import connect

        task_id = str(uuid4())
        speaker = resolve_persona_speaker(voice=voice, digital_human_id=digital_human_id)
        model = model_for_voice(speaker)

        def event(action: str, **payload: object) -> str:
            return json.dumps({
                'header': {'action': action, 'task_id': task_id, 'streaming': 'duplex'},
                'payload': payload,
            })

        audio = bytearray()
        usage = None
        async with asyncio.timeout(30):
            # The provider may wait ~2s for the closing handshake after the
            # final audio frame. Bound only teardown, never the utterance.
            async with connect(
                ENDPOINT,
                additional_headers={'Authorization': f'Bearer {self.api_key}'},
                close_timeout=0.08,
            ) as socket:
                await socket.send(event(
                    'run-task',
                    input={},
                    task_group='audio',
                    task='tts',
                    function='SpeechSynthesizer',
                    model=model,
                    parameters={'text_type': 'PlainText', 'voice': speaker, 'format': 'mp3', 'sample_rate': 24000},
                ))
                if json.loads(await socket.recv())['header'].get('event') != 'task-started':
                    raise RuntimeError('Qwen Audio TTS could not start.')
                await socket.send(event('continue-task', input={'text': text}))
                await socket.send(event('finish-task', input={}))
                async for frame in socket:
                    if isinstance(frame, bytes):
                        audio.extend(frame)
                        continue
                    message = json.loads(frame)
                    header = message['header']
                    status = header.get('event')
                    payload = message.get('payload')
                    counters = payload.get('usage') if isinstance(payload, dict) else None
                    # Some streams send the receipt on result-generated. Keep
                    # the final reported counters and record only once per task.
                    if isinstance(counters, dict) and counters:
                        usage = counters
                    if status == 'task-finished' or (status == 'task-failed' and usage):
                        await record_oral_usage(
                            kind='tts', provider='dashscope', model=model, usage=usage,
                            request_id=header.get('task_id') or '',
                            teacher=digital_human_id, unit='characters',
                            units=usage.get('characters') if usage else None,
                        )
                    if status == 'task-failed':
                        raise RuntimeError('Qwen Audio TTS could not synthesize this reply.')
                    if status == 'task-finished' and audio:
                        path = Path(out_path)
                        path.parent.mkdir(parents=True, exist_ok=True)
                        path.write_bytes(audio)
                        return TtsResult(audio_path=out_path, provider=self.name, mime='audio/mpeg')
                    if status == 'task-finished':
                        break
        raise RuntimeError('Qwen Audio TTS returned no audio.')
