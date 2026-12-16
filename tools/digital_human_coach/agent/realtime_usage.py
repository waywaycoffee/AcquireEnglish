"""Meter terminal events independently of subtitles, without blocking audio."""
from __future__ import annotations

import asyncio
import os
import sys
import uuid
from pathlib import Path
from time import monotonic

try:
    _shared = str(Path(__file__).resolve().parents[3] / "shared")
    if _shared not in sys.path:
        sys.path.insert(0, _shared)
    from digital_human_usage import record_usage_async
except ImportError:
    record_usage_async = None


class RealtimeUsage:
    def __init__(self, model, endpoint, clock=monotonic):
        self.model = model
        self.region = ("ap-southeast-1" if ".ap-southeast-1." in endpoint
                       or "dashscope-intl." in endpoint else "cn-beijing")
        self.session = uuid.uuid4().hex
        self.clock = clock
        self._stop = None
        self._pending = None
        self._first = {}
        self._writes = set()

    def observe(self, event, teacher=""):
        if record_usage_async is None:
            return
        kind = event.get("type")
        if kind == "input_audio_buffer.speech_started":
            self._stop = self._pending = None
        elif kind == "input_audio_buffer.speech_stopped":
            self._stop = self.clock()
            self._pending = None
        elif kind == "response.created":
            rid = (event.get("response") or {}).get("id")
            if rid and self._stop is not None:
                self._pending = (rid, self._stop)
                self._stop = None
        elif kind == "response.audio.delta":
            if (self._pending and event.get("delta")
                    and event.get("response_id") == self._pending[0]):
                self._first[self._pending[0]] = round(1000 * (self.clock() - self._pending[1]))
                self._pending = None
        elif kind == "response.done":
            response = event.get("response") or {}
            rid = response.get("id")
            if self._pending and rid == self._pending[0]:
                self._pending = None
            # Interrupted responses can still cost money. Do not derive any
            # billable quantity from the local stream or from caption length.
            task = asyncio.create_task(record_usage_async(
                source="realtime", kind="realtime", provider="dashscope",
                model=self.model, region=self.region, usage=response.get("usage"),
                request_id=rid or event.get("event_id"), session_id=self.session,
                teacher=teacher or os.getenv("QWEN_REALTIME_TEACHER", ""),
                cancelled=response.get("status") == "cancelled",
                first_audio_ms=self._first.pop(rid, None),
            ))
            self._writes.add(task)
            task.add_done_callback(self._writes.discard)

    async def close(self):
        if self._writes:
            await asyncio.gather(*self._writes, return_exceptions=True)
