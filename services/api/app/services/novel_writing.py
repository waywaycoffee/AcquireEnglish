"""Kill switch for server-side LLM novel / story writing.

Novel content is now authored locally (WorkBuddy / Hunyuan direct writing) and
published as static manuscripts under ``docs/ai漫剧/books`` (then synced to
OSS).  The legacy ECS generators that call DeepSeek are disabled by default,
so the API never writes fiction on its own — neither on startup, nor on a
catalog poll, nor on an explicit client request.

Set ``AE_ENABLE_NOVEL_WRITING=1`` to temporarily re-enable the legacy path
(rollback only).  Reading already generated novels stays available at all
times; this switch only gates *writing*.
"""

from __future__ import annotations

import os

ENV_NAME = "AE_ENABLE_NOVEL_WRITING"
_DISABLED_VALUES = {"", "0", "false", "no", "off", "disabled"}
DISABLED_DETAIL = "服务端小说生成已停用，内容改由本机预生成稿件提供"


def novel_writing_enabled() -> bool:
    """Return True only when the legacy server-side generators are explicitly on."""
    raw = (os.getenv(ENV_NAME, "") or "").strip().lower()
    return raw not in _DISABLED_VALUES


def novel_writing_disabled() -> bool:
    return not novel_writing_enabled()
