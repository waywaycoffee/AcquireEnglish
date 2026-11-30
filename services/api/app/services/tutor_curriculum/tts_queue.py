"""Sentence TTS queue helper: enqueue, prefetch next, clear on abort.

Used by curriculum stream consumers (API-side bookkeeping / future DH bridge).
App has a Dart twin under features/ai_tutor/domain/tutor_tts_queue.dart.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from threading import Lock
from typing import Callable, Deque


@dataclass
class TtsQueue:
    """FIFO of speakable sentences with optional prefetch hook."""

    prefetch: Callable[[str], None] | None = None
    _items: Deque[str] = field(default_factory=deque)
    _lock: Lock = field(default_factory=Lock)
    _aborted: bool = False

    def enqueue(self, sentence: str) -> None:
        text = (sentence or "").strip()
        if not text:
            return
        with self._lock:
            if self._aborted:
                return
            self._items.append(text)
            upcoming = self._items[1] if len(self._items) > 1 else None
        if upcoming and self.prefetch:
            try:
                self.prefetch(upcoming)
            except Exception:
                pass

    def pop(self) -> str | None:
        with self._lock:
            if not self._items:
                return None
            return self._items.popleft()

    def peek(self) -> str | None:
        with self._lock:
            return self._items[0] if self._items else None

    def clear(self) -> None:
        with self._lock:
            self._items.clear()
            self._aborted = True

    def reset(self) -> None:
        with self._lock:
            self._items.clear()
            self._aborted = False

    def __len__(self) -> int:
        with self._lock:
            return len(self._items)
