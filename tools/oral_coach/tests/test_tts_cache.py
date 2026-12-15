import asyncio
import logging
from pathlib import Path
from unittest.mock import AsyncMock

import pytest

from app.config import Settings
from app.pipeline import OralCoachPipeline
from app.providers.base import TtsResult


@pytest.fixture
def coach(tmp_path, caplog):
    caplog.set_level(logging.INFO, logger='uvicorn.coach_tts')
    return OralCoachPipeline(Settings(data_dir=tmp_path, tts_provider='mock'))


def speak(coach, *, teacher='mia', speaker='longanfengyue_v3.1', lang='zh'):
    return coach.synthesize_speech_with_provider(
        '  Hello, Mia!  ', digital_human_id=teacher, tts_voice=speaker, language=lang,
    )


def usage(caplog):
    return [r.getMessage() for r in caplog.records if r.name == 'uvicorn.coach_tts']


@pytest.mark.asyncio
async def test_cold_calls_share_one_render_and_only_publish_complete_audio(coach, caplog):
    started, release = asyncio.Event(), asyncio.Event()

    async def render(text, path, **kwargs):
        assert text == 'Hello, Mia!'
        assert kwargs == dict(voice='longanfengyue_v3.1', digital_human_id='mia', language='zh')
        Path(path).write_bytes(b'a' * 80)
        started.set()
        await release.wait()
        Path(path).write_bytes(b'b' * 160)
        return TtsResult(path, 'qwen-audio')

    coach.tts.synthesize = AsyncMock(side_effect=render)
    tasks = [asyncio.create_task(speak(coach)) for _ in range(8)]
    await asyncio.wait_for(started.wait(), 2)
    cache = coach.settings.data_dir / 'tts' / 'cache'
    assert not list(cache.glob('*.mp3'))
    release.set()
    results = await asyncio.gather(*tasks)
    url, provider = results[0]
    assert provider == 'qwen-audio' and len(set(results)) == 1
    assert (cache / Path(url).name).read_bytes() == b'b' * 160
    assert await speak(coach) == (url, 'cache')
    coach.tts.synthesize.assert_awaited_once()
    assert usage(caplog) == ['coach_tts calls=1 status=ok chars=11']


@pytest.mark.asyncio
async def test_phone_timeout_does_not_cancel_or_duplicate_synthesis(coach):
    started, release = asyncio.Event(), asyncio.Event()

    async def render(text, path, **kwargs):
        started.set()
        await release.wait()
        Path(path).write_bytes(b'a' * 80)
        return TtsResult(path, 'qwen-audio')

    coach.tts.synthesize = AsyncMock(side_effect=render)
    first = asyncio.create_task(speak(coach))
    await asyncio.wait_for(started.wait(), 2)
    first.cancel()
    with pytest.raises(asyncio.CancelledError):
        await first
    retry = asyncio.create_task(speak(coach))
    release.set()
    assert (await retry)[1] == 'qwen-audio'
    assert (await speak(coach))[1] == 'cache'
    coach.tts.synthesize.assert_awaited_once()


@pytest.mark.asyncio
@pytest.mark.parametrize('status', ['failed', 'cancelled', 'empty'])
async def test_incomplete_render_never_poisons_retry(coach, status, caplog):
    async def render(text, path, **kwargs):
        if coach.tts.synthesize.await_count == 1:
            Path(path).write_bytes(b'x' * 80)
            if status == 'failed':
                raise TimeoutError('sensitive upstream message')
            if status == 'cancelled':
                raise asyncio.CancelledError()
            Path(path).write_bytes(b'x')
            return TtsResult(path, 'qwen-audio')
        Path(path).write_bytes(b'b' * 160)
        return TtsResult(path, 'qwen-audio')

    coach.tts.synthesize = AsyncMock(side_effect=render)
    results = await asyncio.gather(speak(coach), speak(coach), return_exceptions=True)
    if status == 'empty':
        assert results == [(None, None)] * 2
    else:
        expected = TimeoutError if status == 'failed' else asyncio.CancelledError
        assert all(isinstance(result, expected) for result in results)
    assert not list((coach.settings.data_dir / 'tts' / 'cache').iterdir())
    assert (await speak(coach))[1] == 'qwen-audio'
    assert coach.tts.synthesize.await_count == 2
    assert usage(caplog) == [
        f'coach_tts calls=1 status={status} chars=11',
        'coach_tts calls=1 status=ok chars=11',
    ]


@pytest.mark.asyncio
async def test_different_teachers_speakers_and_languages_stay_separate(coach):
    def render(text, path, *, digital_human_id, voice, language):
        Path(path).write_bytes(f'{digital_human_id}/{voice}/{language}'.encode().ljust(96))
        return TtsResult(path, 'qwen-audio')

    coach.tts.synthesize = AsyncMock(side_effect=render)
    results = await asyncio.gather(
        speak(coach), speak(coach, teacher='finley'),
        speak(coach, speaker='longshu_v3.1'), speak(coach, lang='en'),
    )
    cache = coach.settings.data_dir / 'tts' / 'cache'
    assert [(cache / Path(url).name).read_text().strip() for url, _ in results] == [
        'mia/longanfengyue_v3.1/zh', 'finley/longanfengyue_v3.1/zh',
        'mia/longshu_v3.1/zh', 'mia/longanfengyue_v3.1/en',
    ]
    assert coach.tts.synthesize.await_count == 4
