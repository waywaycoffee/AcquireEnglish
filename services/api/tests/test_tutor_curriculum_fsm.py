"""Unit tests for curriculum FSM transitions + SentenceBuffer."""

from __future__ import annotations

import tempfile
from pathlib import Path

from app.services.tutor_curriculum.copy_loader import CopyPack
from app.services.tutor_curriculum.fsm import STATE_FLOW, TutorSession, detect_intent
from app.services.tutor_curriculum.memory import Memory
from app.services.tutor_curriculum.streaming import SentenceBuffer
from app.services.tutor_curriculum.tts_queue import TtsQueue


def _session(tmp_path: Path) -> TutorSession:
    mem = Memory(tmp_path / "t.db")
    return TutorSession(user_id="u1", mem=mem)


def test_state_flow_whitelist():
    assert set(STATE_FLOW.keys()) == {
        "level_test",
        "reading",
        "shadow_read",
        "speaking_convo",
        "review_summary",
        "fsrs_review",
    }
    assert "test_done" in STATE_FLOW["level_test"]
    assert "all_read_done" in STATE_FLOW["reading"]


def test_event_transitions(tmp_path: Path):
    s = _session(tmp_path)
    assert s.state == "level_test"

    bad = s.event("shadow_done")
    assert bad["ok"] is False
    assert s.state == "level_test"

    ok = s.event("test_done")
    assert ok["ok"] is True
    assert ok["state"] == "reading"
    assert ok["transition_copy"]

    # in-state loop
    loop = s.event("seg_done")
    assert loop["ok"] is True
    assert loop["state"] == "reading"
    assert loop.get("transition_copy") == ""

    s.event("all_read_done")
    assert s.state == "shadow_read"
    s.event("shadow_done")
    assert s.state == "speaking_convo"
    s.event("convo_end")
    assert s.state == "review_summary"
    s.event("to_review")
    assert s.state == "fsrs_review"
    s.event("review_done")
    assert s.state == "reading"


def test_detect_intent():
    assert detect_intent("太难了听不懂") == "too_hard"
    assert detect_intent("讲个笑话") == "off_topic"
    assert detect_intent("正常回答") is None


def test_sentence_buffer_hard_punct():
    buf = SentenceBuffer(min_len=2)
    parts = buf.feed("你好。下一句！")
    assert parts == ["你好。", "下一句！"]
    assert buf.flush() == ""


def test_sentence_buffer_abbrev_and_flush():
    buf = SentenceBuffer(min_len=2)
    assert buf.feed("Mr. Smith is here. ") == ["Mr. Smith is here."]
    leftover = buf.feed("短")
    assert leftover == []
    assert buf.flush() == "短"


def test_tts_queue_abort_clears():
    q = TtsQueue()
    q.enqueue("第一句。")
    q.enqueue("第二句。")
    assert len(q) == 2
    q.clear()
    assert len(q) == 0
    q.enqueue("打断后不应入队")
    assert len(q) == 0
    q.reset()
    q.enqueue("恢复")
    assert q.pop() == "恢复"


def test_copy_state_title():
    pack = CopyPack()
    assert pack.state_title("reading") == "阅读"
    assert pack.state_title("level_test") in {"定级测评", "level_test"}


def test_review_stays_local(tmp_path: Path):
    s = _session(tmp_path)
    s.add_word("commit", "承诺", "v")
    out = s.review_word("commit", "easy")
    assert out["next_days"] >= 1
    assert out.get("fsrs_main") is False


def test_session_store_reset_no_deadlock(tmp_path: Path, monkeypatch):
    from app.services.tutor_curriculum import session_store as store

    monkeypatch.setattr(
        store.settings, "media_cache_dir", str(tmp_path / "media")
    )
    store._memory = None
    store._sessions.clear()
    store._redis_client = None
    store._redis_checked = False
    s = store.reset_session(7)
    assert s.state == "level_test"
    s2 = store.get_or_create_session(7)
    assert s2 is s
    s3 = store.reset_session(7)
    assert s3 is not s
    assert s3.state == "level_test"


def test_session_store_redis_restore(tmp_path: Path, monkeypatch):
    """In-memory miss + Redis hit restores state; bad Redis never crashes."""
    from app.services.tutor_curriculum import session_store as store

    monkeypatch.setattr(
        store.settings, "media_cache_dir", str(tmp_path / "media")
    )
    monkeypatch.setattr(store.settings, "tutor_curriculum_redis_url", "")
    monkeypatch.setattr(store.settings, "tutor_gpu_redis_url", "")
    store._memory = None
    store._sessions.clear()
    store._redis_client = None
    store._redis_checked = False

    # No Redis configured → plain memory path.
    s = store.get_or_create_session("u-redis")
    s.state = "shadow_read"
    s.history = [("user", "hi"), ("assistant", "hello")]
    s.new_words = ["commit"]
    store.touch_session(s)

    # Simulate process-local miss + fake Redis hit.
    class _FakeRedis:
        def __init__(self):
            self.data = {}

        def ping(self):
            return True

        def get(self, key):
            return self.data.get(key)

        def setex(self, key, _ttl, value):
            self.data[key] = value

        def delete(self, key):
            self.data.pop(key, None)

    fake = _FakeRedis()
    store.persist_session(s)
    # persist with no redis is no-op; inject client and persist again
    store._redis_client = fake
    store._redis_checked = True
    store.persist_session(s)
    assert fake.data

    store._sessions.clear()
    restored = store.get_or_create_session("u-redis")
    assert restored.state == "shadow_read"
    assert restored.history[-1] == ("assistant", "hello")
    assert "commit" in restored.new_words

    # Broken Redis must not raise.
    class _Broken:
        def ping(self):
            raise RuntimeError("down")

        def get(self, *_a, **_k):
            raise RuntimeError("down")

        def setex(self, *_a, **_k):
            raise RuntimeError("down")

        def delete(self, *_a, **_k):
            raise RuntimeError("down")

    store._redis_client = _Broken()
    store.touch_session(restored)
    store._sessions.clear()
    again = store.get_or_create_session("u-redis")
    assert again.state == "level_test"
