"""Server-side novel/story writing is permanently retired.

Novels are authored locally (WorkBuddy / Hunyuan direct writing) and shipped as
static manuscripts; the ECS API must never call DeepSeek to write fiction.
Flashcard stories are a separate product path and are not gated by this switch.
"""

from __future__ import annotations

import asyncio
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app.routers import serial_chapters, shared_vocab_novels, story_from_words
from app.services import flashcard_story, novel_writing

USER = SimpleNamespace(id=1)


def test_switch_is_permanently_off():
    assert novel_writing.novel_writing_enabled() is False
    assert novel_writing.novel_writing_disabled() is True


def test_switch_cannot_be_reenabled_via_env(monkeypatch):
    monkeypatch.setenv("AE_ENABLE_NOVEL_WRITING", "1")
    assert novel_writing.novel_writing_enabled() is False


def test_kick_generate_never_starts_worker(monkeypatch):
    called: list[str] = []
    monkeypatch.setattr(
        shared_vocab_novels,
        "_generate_novel",
        lambda nid: called.append(nid),
    )
    assert shared_vocab_novels.kick_generate("novel-x") is False
    assert called == []


def test_resume_stale_is_noop(monkeypatch):
    scanned: list[str] = []
    monkeypatch.setattr(
        shared_vocab_novels.store,
        "list_resumable_novels",
        lambda: scanned.append("scan") or [],
    )
    assert asyncio.run(
        shared_vocab_novels.resume_stale_shared_novels(force=True)
    ) == 0
    assert scanned == []


def test_generate_novel_never_claims(monkeypatch):
    claimed: list[str] = []
    monkeypatch.setattr(
        shared_vocab_novels.store,
        "claim_for_generation",
        lambda nid: claimed.append(nid),
    )
    asyncio.run(shared_vocab_novels._generate_novel("novel-x"))
    assert claimed == []


def test_enqueue_endpoint_blocked():
    body = shared_vocab_novels.EnqueueBody(book_id="book-x", genres=["校园"])
    with pytest.raises(HTTPException) as exc:
        asyncio.run(
            shared_vocab_novels.enqueue_shared_novels(body, None, USER)
        )
    assert exc.value.status_code == 503


def test_serial_chapter_generation_blocked(monkeypatch):
    monkeypatch.setattr(
        serial_chapters.store,
        "get_chapter_for_date",
        lambda **kwargs: None,
    )
    body = serial_chapters.SerialChapterBody(book_id="book-x")
    with pytest.raises(HTTPException) as exc:
        asyncio.run(serial_chapters.generate_serial_chapter(body, USER))
    assert exc.value.status_code == 503


def test_story_from_words_blocked(monkeypatch):
    def _no_llm():
        raise AssertionError("resolve_deepseek must not be called when disabled")

    monkeypatch.setattr(story_from_words, "resolve_deepseek", _no_llm)
    body = story_from_words.StoryFromWordsBody(words=["apple", "bread", "river"])
    with pytest.raises(HTTPException) as exc:
        asyncio.run(story_from_words.story_from_words(body, USER))
    assert exc.value.status_code == 503


def test_flashcard_story_ignores_novel_kill_switch(monkeypatch):
    """Flashcard stories must still reach DeepSeek when novel writing is off."""
    assert novel_writing.novel_writing_enabled() is False
    called: list[str] = []

    def _llm():
        called.append("resolve")
        return {"key": "", "base": "https://example.invalid", "model": "x"}

    monkeypatch.setattr(flashcard_story, "resolve_deepseek", _llm)
    words = [
        {"lemma": "apple", "pos": "n", "gloss": "苹果"},
        {"lemma": "bread", "pos": "n", "gloss": "面包"},
        {"lemma": "river", "pos": "n", "gloss": "河"},
    ]
    with pytest.raises(RuntimeError, match="LLM_NOT_CONFIGURED"):
        asyncio.run(flashcard_story.generate_story(words))
    assert called == ["resolve"]
