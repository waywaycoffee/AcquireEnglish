"""Capture the actual model requests without sending learner data to a provider."""

import asyncio
import json
from unittest.mock import AsyncMock, MagicMock

import httpx
import pytest

from app.config import Settings
from app.providers import llm
from app.providers.base import PronunciationResult, VideoContext


def _turn(mode='freechat', learner='My dog', style='en_teacher'):
    return dict(
        context=VideoContext(
            scenario_task_id=mode,
            scenario_title='Pets',
            scene_description='A red ball',
            explain_style=style,
            article_excerpt='A puppy in the garden.',
        ),
        learner_text=learner,
        history=[{'role': 'assistant', 'content': 'Who has the ball?'}],
        pronunciation=PronunciationResult(overall=.1, provider='simple', notes='Missing: puppy'),
    )


def _capture(monkeypatch, **kwargs):
    request = AsyncMock(return_value={'text': 'Your dog loves that ball!'})
    monkeypatch.setattr(llm, '_openai_chat_json', request)
    coach = llm.OpenAiLlm(Settings(openai_api_key='test', llm_provider='deepseek'))
    reply = asyncio.run(coach.coach_turn(**_turn(**kwargs)))
    request.assert_awaited_once()
    data = request.await_args.kwargs
    assert data['response_format'] == {'type': 'json_object'}
    assert data['max_tokens'] == 560
    assert reply.text == 'Your dog loves that ball!'
    system, user = data['messages']
    return system['content'], json.loads(user['content'])


@pytest.mark.parametrize('learner', ['My dog', 'Well, he...', 'He go, I mean he goes home.'])
def test_freechat_leaves_the_last_word_to_the_child(monkeypatch, learner):
    system, user = _capture(monkeypatch, learner=learner)
    assert user['mode'] == 'freechat'
    assert 'learner_seems_stuck' not in user and 'pronunciation' not in user
    assert user['learner'] == learner
    assert 'Who has the ball?' in user['history'][-1]['content']
    assert 'A red ball' in user['video'] and 'puppy' in user['article_excerpt']
    assert 'hold the mic' not in user['instructions']
    assert '省略 diagnosis' in user['instructions']
    assert {'literal_en', 'idiomatic_en', 'tip', 'source'} == set(user['format']['diagnosis'])
    for rule in ('直接插话', '不打分', '最后的自我修正', '一个词或半句', '一起说', '一处语法或用词', '不反复问'):
        assert rule in system
    assert '不说中文' in system


def test_bilingual_chat_and_formal_drill_remain_distinct(monkeypatch):
    chat, _ = _capture(monkeypatch, style='zh_teacher')
    assert '中英双语' in chat
    lesson, task = _capture(monkeypatch, mode='video_line')
    assert task['learner_seems_stuck'] and task['pronunciation']['overall'] == .1
    assert task['mode'] == 'video_guided_oral_practice'
    assert '正式课节奏' in lesson


def test_local_freechat_teacher_does_not_append_the_video_drill(monkeypatch):
    client = MagicMock()
    post = client.return_value.__aenter__.return_value.post
    post.return_value = httpx.Response(
        200, request=httpx.Request('POST', 'https://test'), json={'response': 'A red ball!'}
    )
    monkeypatch.setattr(llm.httpx, 'AsyncClient', client)
    asyncio.run(llm.OllamaLlm(Settings()).coach_turn(**_turn()))
    prompt = post.await_args.kwargs['json']['prompt']
    assert '不打分' in prompt and 'Who has the ball?' in prompt
    assert 'hold the mic' not in prompt and 'Missing: puppy' not in prompt
