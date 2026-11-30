"""流式输出与打断协议。

设计要点：
1. 模型吐 token，前端要的是"能播的整句"——中间加 SentenceBuffer 做句子切分。
2. 首句一到就送 TTS，避免等全文生成完才出声，这是首字延迟的主要来源。
3. 打断分两级：客户端断开 HTTP（省算力）+ 服务端取消标志（保证状态干净）。
"""
import threading

from copy_loader import copy
from fsm import FALLBACK_COPY, detect_intent
from llm_client import chat_stream
from prompts import build_messages

# 断句标点
HARD_PUNCT = "。！？!?…"
SOFT_PUNCT = "，,；;、：:"

# 英文缩写，避免 "Mr. Smith" 被切成两句
ABBREV = {"mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "etc", "a.m", "p.m", "no"}


class SentenceBuffer:
    """把 token 流切成可播报的句子。

    - 中文强标点立即切
    - 英文句号要求后接空格才算句末，且排除 Mr. / Dr. 这类缩写
    - 逗号类只在累计够长时切，避免"嗯，"占用一次 TTS
    - 短于 min_len 的片段不单独成句，并回下一句，避免丢字
    """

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
                break                      # 太短，等下一段一起成句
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
                    return None            # 句号在缓冲区末尾，等下一个字符再判断
                if s[i + 1] not in " \n\t":
                    continue               # 3.14、U.S.A 这类不切
                head = s[:i].rstrip()
                start = len(head) - 1
                while start >= 0 and (head[start].isalpha() or head[start] == "."):
                    start -= 1
                word = head[start + 1:].lower().rstrip(".")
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
    """按 user_id 保存取消标志。一次会话同时只允许一个生成。"""

    def __init__(self):
        self._flags = {}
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
    """产出 SSE 事件字典序列。

    事件类型：
        meta      {state, intent, ui_hint}
        sentence  {index, text}        整句，直接送 TTS
        delta     {text}               原始增量，用于字幕逐字显示
        end       {reply, cancelled, sentences}
    """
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
        "ui_title": copy.get(f"states.{session.state}.ui_title"),
        "intent": intent,
        "ui_hint": ui_hint,
    }

    messages = build_messages(session.state, session._profile(), session.history, text, fallback)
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

    # 打断时保留已说出的部分进历史，避免下一轮模型"不知道刚说到哪"
    session.history.append(("user", text))
    if acc:
        session.history.append(("assistant", acc + ("（此处被打断）" if cancelled else "")))
    session._trim_history()
    session._record("chat_stream_cancelled" if cancelled else "chat_stream", text[:40])

    yield {
        "type": "end",
        "reply": acc,
        "cancelled": cancelled,
        "sentences": sentences,
        "state": session.state,
    }


def sse(event: dict) -> str:
    """事件转 SSE 文本帧。"""
    import json
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n"
