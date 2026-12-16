"""Optional usage receipts for the oral worker, including concurrent sessions."""

from __future__ import annotations

import math
import re
import sys
from contextlib import contextmanager
from contextvars import ContextVar
from pathlib import Path

_SHARED = Path(__file__).resolve().parents[3] / 'shared'
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

try:
    from digital_human_usage import record_usage_async
except ImportError:  # Standalone coach installations may lack the shared ledger.
    record_usage_async = None

# Scoped to the current asyncio task. Tasks spawned for TTS inherit the session
# of the first actual request, even if other callers coalesce onto that task.
_session: ContextVar[tuple[str, str]] = ContextVar('oral_usage', default=('', ''))


@contextmanager
def usage_session(session_id: str, teacher: str):
    token = _session.set((session_id, teacher))
    try:
        yield
    finally:
        _session.reset(token)


async def record_oral_usage(
    *, provider: str, model: str, kind: str, usage: object, request_id: str = '',
    teacher: str | None = None, unit: str = '', units: object = None,
) -> None:
    """Forward only vendor counters and identifiers, never prompts or recordings."""
    if record_usage_async is None:
        return
    try:
        from .providers.qwen_audio_tts import PERSONA_VOICES

        sid, selected = _session.get()
        persona = (teacher or selected or '').strip().lower()
        # Only server-generated session UUIDs and known teacher IDs are valid.
        quantity = {}
        if (unit and type(units) in (int, float)
                and math.isfinite(units) and units >= 0):
            quantity = {'unit': unit, 'units': units}
        await record_usage_async(
            source='oral', provider=provider, model=model, kind=kind,
            usage=usage if isinstance(usage, dict) else None,
            request_id=request_id if isinstance(request_id, str) else '',
            session_id=sid if re.fullmatch(r'[0-9a-f]{32}', sid) else '',
            teacher=persona if persona in PERSONA_VOICES else '',
            **quantity,
        )
    except Exception:
        # Accounting must not drop a completed utterance or trigger a retry.
        return
