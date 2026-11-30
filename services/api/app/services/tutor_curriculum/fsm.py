"""状态机核心：教学环节由程序控制，大模型只在当前环节内生成内容。"""

from __future__ import annotations

from .copy_loader import copy
from .llm_client import chat as llm_chat
from .memory import Memory
from .prompts import build_messages

MAX_HISTORY_TURNS = 8

STATE_FLOW = {
    "level_test": {"test_done": "reading"},
    "reading": {"seg_done": "reading", "all_read_done": "shadow_read"},
    "shadow_read": {"shadow_done": "speaking_convo"},
    "speaking_convo": {"convo_end": "review_summary"},
    "review_summary": {"to_review": "fsrs_review", "to_new_read": "reading"},
    "fsrs_review": {"review_done": "reading"},
}

TRANSITION_COPY = {
    ("level_test", "reading"): "transitions.test2read",
    ("reading", "shadow_read"): "transitions.read2shadow",
    ("shadow_read", "speaking_convo"): "transitions.shadow2convo",
    ("speaking_convo", "review_summary"): "transitions.convo2review",
    ("review_summary", "fsrs_review"): "transitions.review2fsrs",
    ("fsrs_review", "reading"): "transitions.fsrs2read",
}

INTENT_RULES = [
    ("ask_answer", ("答案", "直接告诉", "是多少")),
    ("too_hard", ("太难", "听不懂", "不明白", "不会")),
    ("too_easy", ("太简单", "无聊", "没意思")),
    ("off_topic", ("你是谁", "讲个笑话", "聊点别的", "游戏", "电影推荐")),
    ("low_mood", ("不想学", "好累", "烦", "没心情")),
]

FALLBACK_COPY = {
    "off_topic": "fallback.off_topic",
    "too_hard": "fallback.too_hard",
    "too_easy": "fallback.too_easy",
    "ask_answer": "fallback.give_answer",
    "low_mood": "fallback.low_mood",
    "repeat_wrong": "fallback.2wrong",
}


def detect_intent(text: str) -> str | None:
    for name, keywords in INTENT_RULES:
        if any(k in text for k in keywords):
            return name
    return None


class TutorSession:
    def __init__(self, user_id: str, mem: Memory):
        self.user_id = user_id
        self.mem = mem
        self.state = "level_test"
        self.history: list = []
        self.new_words: list = []
        self.wrong_streak = 0
        self.log: list = []
        self.cancel_event = None

    def _profile(self) -> dict:
        return {
            "level": self.mem.get_level(self.user_id),
            "top_errors": self.mem.top_errors(self.user_id),
            "due_words": self.mem.due_words(self.user_id),
            "new_words": self.new_words,
        }

    def _trim_history(self) -> None:
        keep = MAX_HISTORY_TURNS * 2
        if len(self.history) > keep:
            self.history = self.history[-keep:]

    def _record(self, action: str, detail: str = "") -> None:
        self.log.append({"state": self.state, "action": action, "detail": detail})

    def chat(self, text: str) -> dict:
        intent = detect_intent(text)
        fallback = None
        ui_hint = ""

        if intent:
            fallback = intent
            ui_hint = copy.get(FALLBACK_COPY[intent])
            self._record("fallback", intent)
        elif self.wrong_streak >= 2:
            fallback = "repeat_wrong"
            ui_hint = copy.get(FALLBACK_COPY["repeat_wrong"])

        messages = build_messages(
            self.state, self._profile(), self.history, text, fallback
        )
        reply = llm_chat(messages, mock_state=self.state)

        self.history.append(("user", text))
        self.history.append(("assistant", reply))
        self._trim_history()
        self._record("chat", text[:40])

        return {
            "state": self.state,
            "reply": reply,
            "ui_hint": ui_hint,
            "intent": intent,
            "fallback": fallback,
        }

    def event(self, name: str) -> dict:
        allowed = STATE_FLOW.get(self.state, {})
        if name not in allowed:
            return {
                "ok": False,
                "state": self.state,
                "error": f"当前环节不支持事件 {name}",
            }

        prev = self.state
        nxt = allowed[name]

        if nxt == prev:
            self._record("event_in_state", name)
            return {"ok": True, "state": self.state, "transition_copy": ""}

        self.state = nxt
        self.wrong_streak = 0

        if nxt == "review_summary":
            for w in self.new_words:
                self.mem.add_word(self.user_id, w, "", "")
        if prev == "review_summary" and nxt in ("reading", "fsrs_review"):
            if nxt == "reading":
                self.new_words = []

        self._record("transition", f"{prev}->{nxt}")
        return {
            "ok": True,
            "state": self.state,
            "prev_state": prev,
            "transition_copy": copy.get(TRANSITION_COPY.get((prev, nxt), ""), ""),
        }

    def add_word(self, word: str, meaning: str = "", pos: str = "") -> dict:
        if word and word not in self.new_words:
            self.new_words.append(word)
        self.mem.add_word(self.user_id, word, meaning, pos)
        return {"added": word, "copy": copy.get("states.reading.word_added")}

    def mark_error(self, tag: str) -> dict:
        self.mem.add_error(self.user_id, tag)
        return {"tag": tag}

    def review_word(self, word: str, rating: str) -> dict:
        # Curriculum-local spacing only — do not write App daily_review / main FSRS.
        days = self.mem.review(self.user_id, word, rating)
        return {
            "word": word,
            "next_days": days,
            "copy": copy.get(
                "states.fsrs_review.next_interval", interval=f"{days}天"
            ),
            "fsrs_main": False,
        }

    def set_level(self, level: str) -> dict:
        self.mem.set_level(self.user_id, level)
        return {"level": level}
