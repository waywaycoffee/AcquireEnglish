import pytest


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
