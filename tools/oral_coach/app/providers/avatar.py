from __future__ import annotations

from ..config import Settings
from .base import AvatarCue



class NoneAvatar:
    name = "none"

    async def cue(self, text: str) -> AvatarCue:
        return AvatarCue(provider=self.name, action="none", text=text)


class MuseTalkAvatar:
    name = "musetalk"

    async def cue(self, text: str) -> AvatarCue:
        return AvatarCue(
            provider=self.name,
            action="speak_text",
            text=text,
        )


class LivePortraitAvatar:
    name = "liveportrait"

    async def cue(self, text: str) -> AvatarCue:
        return AvatarCue(
            provider=self.name,
            action="speak_text",
            text=text,
        )


def build_avatar(settings: Settings):
    name = settings.avatar_provider
    if name == "musetalk":
        return MuseTalkAvatar()
    if name == "liveportrait":
        return LivePortraitAvatar()
    return NoneAvatar()
