"""Check the real Qwen relay arguments without a room or vendor connection."""

import asyncio
import sys
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock

from agent import main


def test_realtime_audio_gets_spoken_turn_rules_without_expression_tags(monkeypatch):
    relay = AsyncMock()
    monkeypatch.setenv('ORAL_REALTIME_PROVIDER', 'qwen')
    monkeypatch.setitem(sys.modules, 'agent.qwen_realtime', SimpleNamespace(relay=relay))
    monkeypatch.setitem(sys.modules, 'agent.models', MagicMock())
    monkeypatch.setitem(sys.modules, 'livekit.plugins', MagicMock())
    agents = MagicMock()
    agents.Agent = MagicMock
    monkeypatch.setitem(sys.modules, 'livekit.agents', agents)

    ctx = MagicMock()
    ctx.connect = AsyncMock()
    participant = object()

    async def join():
        # Let the worker receive the current lesson before it chooses a prompt.
        ctx.room.on.return_value.call_args.args[0](SimpleNamespace(
            topic='coach.context', participant=participant, data=b'{"excerpt":"A puppy."}',
        ))
        return participant

    ctx.wait_for_participant = join
    asyncio.run(main.entrypoint(ctx))
    relay.assert_awaited_once()
    _, _, prompt, context, *_ = relay.await_args.args
    assert context['excerpt'] == 'A puppy.'
    assert '【表情' not in prompt
    for cue in ('直接插话', '静听', '不打分', '一个词或半句', '一起说', '最后改口', '地道重述', '不重问'):
        assert cue in prompt
