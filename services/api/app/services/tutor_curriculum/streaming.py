"""流式输出与打断协议：SentenceBuffer + SSE 事件。"""

from __future__ import annotations

import json
import threading

from .copy_loader import copy
from .fsm import FALLBACK_COPY, detect_intent
from .llm_client import chat_stream
from .prompts import build_messages

HARD_PUNCT = "。！？!?…"
SOFT_PUNCT = "，,；;、：:"
ABBREV = {
    "mr",
    "mrs",
    "ms",
    "dr",
    "prof",
    "st",
    "jr",
    "sr",
    "vs",
    "etc",
    "a.m",
    "p.m",
    "no",
}


class SentenceBuffer:
    def __init__(self, min_len: int = 4, soft_len: int = 20, max_len: int = 44):
        self.buf = ""
        self.min_len = min_len
        self.soft_len = soft_len
        self.max_len = max_len

    def feed(self, chunk: str) -> list:
        self.buf += chunk
        out = []
        while True:
            cut = self._find_cut(self.buf)
            if cut is None:
                break
            candidate = self.buf[:cut]
            if len(candidate.strip()) < self.min_len:
                break
            self.buf = self.buf[cut:]
            sentence = candidate.strip()
            if sentence:
                out.append(sentence)
        return out

    def flush(self) -> str:
        rest = self.buf.strip()
        self.buf = ""
        return rest

    def _find_cut(self, s: str):
        for i, ch in enumerate(s):
            if ch in HARD_PUNCT:
                j = i
                while j < len(s) and s[j] in HARD_PUNCT:
                    j += 1
                return j
            if ch == ".":
                if i + 1 >= len(s):
                    return None
                if s[i + 1] not in " \n\t":
                    continue
                head = s[:i].rstrip()
                start = len(head) - 1
                while start >= 0 and (head[start].isalpha() or head[start] == "."):
                    start -= 1
                word = head[start + 1 :].lower().rstrip(".")
                if word in ABBREV:
                    continue
                return i + 1
            if ch in SOFT_PUNCT and i + 1 >= self.soft_len:
                return i + 1
        if len(s) >= self.max_len:
            space = s.rfind(" ", 0, self.max_len)
            return space + 1 if space > 0 else len(s)
        return None


class StreamController:
    def __init__(self):
        self._flags: dict[str, threading.Event] = {}
        self._lock = threading.Lock()

    def begin(self, user_id: str):
        with self._lock:
            ev = threading.Event()
            self._flags[user_id] = ev
            return ev

    def cancel(self, user_id: str) -> bool:
        with self._lock:
            ev = self._flags.get(user_id)
        if ev:
            ev.set()
            return True
        return False

    def finish(self, user_id: str):
        with self._lock:
            self._flags.pop(user_id, None)


controller = StreamController()


def stream_reply(session, text: str):
    intent = detect_intent(text)
    fallback = None
    ui_hint = ""
    if intent:
        fallback = intent
        ui_hint = copy.get(FALLBACK_COPY[intent])
    elif session.wrong_streak >= 2:
        fallback = "repeat_wrong"
        ui_hint = copy.get(FALLBACK_COPY["repeat_wrong"])

    yield {
        "type": "meta",
        "state": session.state,
        "ui_title": copy.state_title(session.state),
        "intent": intent,
        "ui_hint": ui_hint,
    }

    messages = build_messages(
        session.state, session._profile(), session.history, text, fallback
    )
    cancel_ev = session.cancel_event
    buf = SentenceBuffer()
    acc = ""
    sentences = []
    idx = 0
    cancelled = False

    for delta in chat_stream(messages, mock_state=session.state):
        if cancel_ev is not None and cancel_ev.is_set():
            cancelled = True
            break
        acc += delta
        yield {"type": "delta", "text": delta}
        for s in buf.feed(delta):
            idx += 1
            sentences.append(s)
            yield {"type": "sentence", "index": idx, "text": s}

    if not cancelled:
        rest = buf.flush()
        if rest:
            idx += 1
            sentences.append(rest)
            yield {"type": "sentence", "index": idx, "text": rest}

    session.history.append(("user", text))
    if acc:
        session.history.append(
            ("assistant", acc + ("（此处被打断）" if cancelled else ""))
        )
    session._trim_history()
    session._record(
        "chat_stream_cancelled" if cancelled else "chat_stream", text[:40]
    )

    yield {
        "type": "end",
        "reply": acc,
        "cancelled": cancelled,
        "sentences": sentences,
        "state": session.state,
        "ui_title": copy.state_title(session.state),
    }


def sse(event: dict) -> str:
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n"
