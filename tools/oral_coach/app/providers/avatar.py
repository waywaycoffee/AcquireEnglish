from __future__ import annotations

import asyncio
import logging
import time

import httpx

from ..config import Settings
from .base import AvatarCue

logger = logging.getLogger(__name__)


class NoneAvatar:
    name = "none"

    async def cue(self, text: str) -> AvatarCue:
        return AvatarCue(provider=self.name, action="none", text=text)


class LiveTalkingAvatar:
    name = "livetalking"

    def __init__(self, probe_url: str, client_url: str | None = None):
        self.probe_url = probe_url.rstrip("/")
        self.client_url = (client_url or probe_url).rstrip("/")

        self._reachable = False
        self._expires = 0.0
        self._probe: asyncio.Task[None] | None = None

    async def _check(self) -> bool:
        # The ECS-to-GPU hop uses the private network, never a system proxy.
        async with httpx.AsyncClient(timeout=1.5, trust_env=False) as client:
            response = await client.get(f"{self.probe_url}/")
            return response.status_code in (200, 301, 302, 307, 308)

    async def _refresh(self) -> None:
        try:
            self._reachable = await asyncio.wait_for(self._check(), timeout=2.0)
        except Exception as exc:
            self._reachable = False
            logger.debug("livetalking probe unavailable: %s", exc)
        finally:
            self._expires = time.monotonic() + (30 if self._reachable else 10)
            self._probe = None

    async def cue(self, text: str) -> AvatarCue:
        # The audio is already ready. Never delay it for an optional video.
        now = time.monotonic()
        if self.probe_url and self._probe is None and now >= self._expires:
            self._probe = asyncio.create_task(self._refresh())
        reachable = self._reachable and now < self._expires
        return AvatarCue(
            provider=self.name,
            # App connects via WebRTC then speaks coach text with sessionid.
            action="livetalking_connect" if reachable else "livetalking_offline",
            text=text,
            # Always hand the phone a public HTTPS URL (not Tailscale).
            livetalking_url=self.client_url,
        )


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
    if name == "livetalking":
        return LiveTalkingAvatar(
            settings.livetalking_url,
            client_url=settings.livetalking_client_url,
        )
    if name == "musetalk":
        return MuseTalkAvatar()
    if name == "liveportrait":
        return LivePortraitAvatar()
    return NoneAvatar()
