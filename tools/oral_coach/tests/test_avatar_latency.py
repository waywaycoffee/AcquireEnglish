import asyncio

import pytest

from app.providers.avatar import LiveTalkingAvatar


@pytest.mark.asyncio
async def test_slow_video_never_delays_speech_and_recovers(monkeypatch):
    avatar = LiveTalkingAvatar("http://gpu", "https://example.org/video")
    ready = asyncio.Event()
    calls = []

    async def delayed():
        calls.append(1)
        await ready.wait()
        return True

    monkeypatch.setattr(avatar, "_check", delayed)
    replies = await asyncio.wait_for(
        asyncio.gather(*(avatar.cue(str(i)) for i in range(20))), timeout=0.25
    )
    assert all(c.action == "livetalking_offline" for c in replies)
    assert [c.text for c in replies] == list(map(str, range(20)))
    assert len(calls) == 1
    ready.set()
    await avatar._probe
    cue = await avatar.cue("next")
    assert cue.action == "livetalking_connect"
    assert cue.livetalking_url == "https://example.org/video"
    assert len(calls) == 1


@pytest.mark.asyncio
async def test_offline_does_not_retry_every_turn(monkeypatch):
    avatar = LiveTalkingAvatar("http://gpu")
    calls = []

    async def broken():
        calls.append(1)
        raise TimeoutError()

    monkeypatch.setattr(avatar, "_check", broken)
    await avatar.cue("first")
    await avatar._probe
    assert (await avatar.cue("second")).action == "livetalking_offline"
    assert len(calls) == 1
    avatar._expires = 0
    await avatar.cue("retry")
    await avatar._probe
    assert len(calls) == 2


@pytest.mark.asyncio
async def test_default_speech_uses_local_avatar(monkeypatch):
    from app.config import Settings
    from app.providers.avatar import build_avatar

    monkeypatch.delenv("AVATAR_PROVIDER", raising=False)
    avatar = build_avatar(Settings.from_env())
    cue = await avatar.cue("Hello")
    assert cue.provider == "none"
    assert cue.action == "none"
    assert cue.text == "Hello"
