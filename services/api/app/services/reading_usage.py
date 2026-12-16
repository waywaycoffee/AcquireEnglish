"""Anonymous usage for the digital teacher, separate from the account ledger."""

from __future__ import annotations

import logging
import math
import re
import sys
from contextlib import asynccontextmanager
from contextvars import ContextVar
from pathlib import Path
from typing import Any

log = logging.getLogger(__name__)

# The API and shared/ can be rolled out independently.
try:
    for base in Path(__file__).resolve().parents:
        shared = base / "shared"
        if (shared / "digital_human_usage.py").is_file():
            if str(shared) not in sys.path:
                sys.path.insert(0, str(shared))
            break
    from digital_human_usage import record_usage_async
except ImportError:
    record_usage_async = None

# Providers also serve unrelated jobs. Capture only inside a reading request,
# and flush counters outside any provider timeout / local GPU lock.
_events: ContextVar[list[dict[str, Any]] | None] = ContextVar("reading_usage", default=None)
_COUNTERS = frozenset({
    "input_tokens", "output_tokens", "prompt_tokens", "completion_tokens", "total_tokens",
    "input_audio_tokens", "output_audio_tokens", "prompt_cache_hit_tokens",
    "prompt_cache_miss_tokens", "cache_read_input_tokens", "duration", "seconds", "characters",
})
_BREAKDOWNS = frozenset({
    "input_tokens_details", "output_tokens_details", "prompt_tokens_details",
    "completion_tokens_details", "input_token_details", "output_token_details",
})
_PARTS = frozenset({"cached_tokens", "audio_tokens", "audio", "text_tokens", "text",
                    "image_tokens", "video_tokens", "reasoning_tokens"})


@asynccontextmanager
async def collect(session_id: str | None):
    """None disables collection. An empty ID permits unlinked audio calls."""
    events = [] if session_id is not None and record_usage_async is not None else None
    token = _events.set(events)
    try:
        yield
    finally:
        _events.reset(token)
        if events:
            # Never forward a client-provided account or a room name as a session.
            sid = session_id if re.fullmatch(r"[0-9a-f]{32}|cmp_[0-9a-f]{12}", session_id or "") else ""
            for event in events:
                try:
                    await record_usage_async(source="reading", session_id=sid, teacher="", **event)
                except Exception as exc:
                    log.warning("Reading usage unavailable (%s)", type(exc).__name__)


def observe(
    provider: str,
    model: str,
    usage: Any,
    request_id: str = "",
    *,
    kind: str = "chat",
    unit: str = "",
    estimate: float = 0,
) -> None:
    events = _events.get()
    if events is None:
        return
    # Drop any non-counter extensions (including echoed text) before the
    # asynchronous write. Keep supported nested token breakdowns intact.
    data = None
    if isinstance(usage, dict):
        data = {k: v for k, v in usage.items() if k in _COUNTERS and type(v) in (int, float)}
        for key in _BREAKDOWNS.intersection(usage):
            value = usage[key]
            if isinstance(value, dict):
                data[key] = {k: v for k, v in value.items() if k in _PARTS and type(v) in (int, float)}
    event = dict(
        provider=provider, model=model if isinstance(model, str) else "",
        usage=data, request_id=request_id if isinstance(request_id, str) else "",
        kind=kind,
    )
    if unit:
        units = (data or {}).get(unit)
        if unit == "seconds" and units is None:
            units = (data or {}).get("duration")
        if type(units) in (float, int) and 0 <= units < 1e12 and math.isfinite(units):
            event.update(unit=unit, units=units)
        else:
            event.update(unit=unit, units=estimate, measured=False)
    events.append(event)


def deepseek(payload: Any, requested_model: str) -> None:
    if isinstance(payload, dict):
        observe(
            "deepseek", payload.get("model") or requested_model,
            payload.get("usage"), payload.get("id") or payload.get("request_id"),
        )
