"""Hard kill switch for server-side LLM novel / story writing.

Novel content is authored locally in WorkBuddy and published as static
manuscripts under ``docs/ai漫剧/books`` (then synced to OSS).  The legacy ECS
generators that call DeepSeek are **permanently retired**: the API never writes
fiction on its own — not on startup, not on a catalog poll, not on an explicit
client request, and not by setting any environment variable.

Reading already generated novels stays available at all times; this module only
gates *writing*.

If server-side writing is ever needed again, build it as a new, separately
reviewed feature instead of flipping a flag here.
"""

from __future__ import annotations

DISABLED_DETAIL = "服务端小说生成已下线，内容由 WorkBuddy 本机生成后发布"


def novel_writing_enabled() -> bool:
    """Always False — server-side generation was retired on 2026-12-06."""
    return False


def novel_writing_disabled() -> bool:
    return True
