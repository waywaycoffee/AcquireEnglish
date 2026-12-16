"""No external network or billing service: exercise the provider boundaries."""

import asyncio
from contextlib import asynccontextmanager
from functools import partial
import json
import sys
from types import SimpleNamespace
from unittest.mock import AsyncMock

import httpx
import pytest

from app import provider_usage
from app.config import Settings
from app.pipeline import OralCoachPipeline
from app.providers.base import VideoContext
from app.providers.llm import _openai_chat_json


@pytest.fixture
def ledger(monkeypatch):
    sink = AsyncMock()
    monkeypatch.setattr(provider_usage, 'record_usage_async', sink)
    return sink


def _mock_http(monkeypatch, handler):
    client = partial(httpx.AsyncClient, transport=httpx.MockTransport(handler))
    monkeypatch.setattr(httpx, 'AsyncClient', client)


def _mock_speech(monkeypatch, *events):
    class Socket:
        async def send(self, message):
            pass

        async def recv(self):
            return '{"header":{"event":"task-started"}}'

        async def __aiter__(self):
            yield b'encoded-private-speech' * 10
            for status, usage in events:
                yield json.dumps({
                    'header': {'event': status, 'task_id': 'tts-task'},
                    'payload': {'usage': usage, 'output': {'text': 'private transcript'}},
                })

    @asynccontextmanager
    async def connect(*args, **kwargs):
        yield Socket()

    monkeypatch.setitem(sys.modules, 'websockets.asyncio.client', SimpleNamespace(connect=connect))


@pytest.mark.asyncio
async def test_session_accounts_for_real_calls_only(monkeypatch, tmp_path, ledger):
    tokens = dict(prompt_tokens=81, completion_tokens=12, prompt_cache_hit_tokens=64,
                  completion_tokens_details={'reasoning_tokens': 2})

    def handle(request):
        if request.url.path.endswith('/listen'):
            return httpx.Response(200, json={
                'metadata': {'duration': 1.25, 'request_id': 'asr-a', 'sha256': 'private'},
                'results': {'channels': [{'alternatives': [{'transcript': 'private answer'}]}]},
            })
        topics = 'pregenerate_oral_qa_topics' in request.content.decode()
        content = {'topics': ['A question?']} if topics else {'text': 'private reply'}
        return httpx.Response(200, json={
            'id': 'prep' if topics else 'turn', 'usage': tokens,
            'model': 'deepseek-chat', 'choices': [{'message': {'content': json.dumps(content)}}],
        })

    _mock_http(monkeypatch, handle)
    _mock_speech(monkeypatch, ('result-generated', {'characters': 2}),
                 ('task-finished', {'characters': 11}))
    pipeline = OralCoachPipeline(Settings(
        data_dir=tmp_path, asr_provider='deepgram', deepgram_api_key='private-key',
        llm_provider='deepseek', openai_api_key='private-key',
        tts_provider='qwen-audio', dashscope_api_key='private-key',
    ))
    session = pipeline.create_session(VideoContext(scenario_task_id='freechat'))
    audio = tmp_path / 'private.wav'
    audio.write_bytes(b'private recording')
    await pipeline.ensure_talk_topics(session)
    await pipeline.ensure_talk_topics(session)
    draft = await pipeline.create_draft(session, str(audio))
    result = await pipeline.confirm_draft(session, draft.draft_id)
    _, provider = await pipeline.synthesize_speech_with_provider(
        result.coach_text, digital_human_id='mia', language='en',
    )
    assert provider == 'cache'
    rows = [call.kwargs for call in ledger.await_args_list]
    assert [row['request_id'] for row in rows] == ['prep', 'asr-a', 'turn', 'tts-task']
    assert all(row['source'] == 'oral' and row['teacher'] == 'mia' and
               row['session_id'] == session.id for row in rows)
    assert 'private' not in str(rows)
    prep, asr, chat, tts = rows
    assert prep['usage'] == chat['usage'] == tokens
    assert (chat['kind'], chat['provider'], chat['model']) == ('chat', 'deepseek', 'deepseek-chat')
    assert (asr['kind'], asr['units'], asr['unit']) == ('asr', 1.25, 'seconds')
    assert tts['model'] == 'qwen-audio-3.1-tts-plus'
    assert (tts['kind'], tts['units'], tts['unit']) == ('tts', 11, 'characters')


@pytest.mark.asyncio
async def test_anonymous_tts_uses_last_reported_units_or_leaves_missing(monkeypatch, tmp_path, ledger):
    pipeline = OralCoachPipeline(Settings(
        data_dir=tmp_path, tts_provider='qwen-audio', dashscope_api_key='test',
    ))
    for raw in ({'characters': 23}, None):
        _mock_speech(monkeypatch, ('result-generated', raw), ('task-finished', None))
        text = f'Sample number {ledger.await_count}'
        url, source = await pipeline.synthesize_speech_with_provider(text, digital_human_id='leo')
        assert url and source == 'qwen-audio'
        row = ledger.await_args.kwargs
        assert row['session_id'] == '' and row['teacher'] == 'leo'
        assert row.get('units') == (23 if raw else None)
        assert row['usage'] == raw
    assert ledger.await_count == 2


@pytest.mark.asyncio
async def test_concurrent_sessions_are_isolated_and_untrusted_ids_are_omitted(ledger):
    async def report(sid, teacher, rid):
        with provider_usage.usage_session(sid, teacher):
            await asyncio.sleep(0)
            await provider_usage.record_oral_usage(
                provider='openai', kind='chat', model='gpt-4o-mini', usage=None, request_id=rid,
            )

    await asyncio.gather(report('a' * 32, 'leo', 'one'), report('b' * 32, 'mia', 'two'),
                         report('student-room', 'student@example.com', 'other'))
    rows = {call.kwargs['request_id']: (call.kwargs['session_id'], call.kwargs['teacher'])
            for call in ledger.await_args_list}
    assert rows == {'one': ('a' * 32, 'leo'), 'two': ('b' * 32, 'mia'), 'other': ('', '')}


@pytest.mark.asyncio
async def test_invalid_assistant_json_is_metered_and_sink_failure_never_retries(monkeypatch, tmp_path, ledger):
    settings = Settings(data_dir=tmp_path, llm_provider='openai')
    replies = iter(['invalid json', '{}', '{}'])
    _mock_http(monkeypatch, lambda _: httpx.Response(200, json={
        'choices': [{'message': {'content': next(replies)}}],
    }))
    with pytest.raises(json.JSONDecodeError):
        await _openai_chat_json(settings, messages=[], temperature=.5)
    assert ledger.await_count == 1
    row = ledger.await_args.kwargs
    assert row['request_id'] == row['teacher'] == row['session_id'] == ''
    assert row['usage'] is None and 'units' not in row
    ledger.side_effect = OSError('unavailable')
    assert await _openai_chat_json(settings, messages=[], temperature=.5) == {}
    monkeypatch.setattr(provider_usage, 'record_usage_async', None)
    assert await _openai_chat_json(settings, messages=[], temperature=.5) == {}
    assert ledger.await_count == 2


@pytest.mark.asyncio
async def test_shared_ledger_keeps_only_anonymous_vendor_counters(monkeypatch, tmp_path):
    costs = pytest.importorskip('digital_human_usage')
    path = tmp_path / 'receipts.sqlite3'
    monkeypatch.setenv('AE_COACH_COST_DB', str(path))
    monkeypatch.setenv('AE_COACH_COST_REGION', 'cn-beijing')
    _mock_http(monkeypatch, lambda _: httpx.Response(200, json={
        'id': 'private-provider-request',
        'model': 'deepseek-v4-flash',
        'usage': {'prompt_tokens': 30, 'prompt_cache_hit_tokens': 8,
                  'completion_tokens': 4, 'extra': 'private notes'},
        'choices': [{'message': {'content': '{"text":"private answer"}'}}],
    }))
    settings = Settings(data_dir=tmp_path, llm_provider='deepseek', openai_api_key='private',
                        tts_provider='qwen-audio', dashscope_api_key='private')
    pipeline = OralCoachPipeline(settings)
    session = pipeline.create_session(VideoContext(scenario_task_id='freechat'))
    _mock_speech(monkeypatch, ('task-finished', {'characters': 11}))
    # Duplicate response IDs are a single provider receipt.
    with provider_usage.usage_session(session.id, 'mia'):
        for _ in range(2):
            await _openai_chat_json(settings, messages=[], temperature=.5)
        await pipeline.synthesize_speech('private speech', digital_human_id='mia')

    with costs.ledger(path, readonly=True) as db:
        chat, tts = [dict(row) for row in db.execute('SELECT * FROM calls ORDER BY kind')]
    assert chat['session'] and chat['session'] == tts['session']
    assert (chat['input_tokens'], chat['cached_tokens'], chat['output_tokens']) == (30, 8, 4)
    assert chat['status'] == tts['status'] == 'priced'
    assert chat['price_nano'] > 0 and tts['price_nano'] == 1_540_000
    assert tts['unit'] == 'characters' and tts['units'] == 11
    assert 'private' not in str([chat, tts]) and session.id not in str([chat, tts])
