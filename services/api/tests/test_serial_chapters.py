"""Unit tests for serial manga chapter validator + routing (mocked LLM)."""

from __future__ import annotations

from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

import pytest
from fastapi.testclient import TestClient

from app.deps import get_current_user
from app.main import app
from app.services import serial_chapter_store as store
from app.services.curriculum_vocab import CurriculumVocabIndex
from app.services.serial_chapter_validator import (
    check_target_coverage,
    find_out_of_vocab,
    validate_chapter,
)


@pytest.fixture(autouse=True)
def _tmp_db(tmp_path, monkeypatch):
    # This module exercises the legacy server-side generator; opt in explicitly.
    monkeypatch.setenv("AE_ENABLE_NOVEL_WRITING", "1")
    monkeypatch.setenv("MEDIA_CACHE_DIR", str(tmp_path / "media"))
    from app.config import settings

    settings.media_cache_dir = str(tmp_path / "media")
    path = store._db_path()  # noqa: SLF001
    if path.exists():
        path.unlink()
    yield
    if path.exists():
        path.unlink(missing_ok=True)


def test_target_coverage_missing():
    missing = check_target_coverage("今天去学校。", ["notice", "application"])
    assert missing == ["notice", "application"]


def test_target_coverage_ok():
    content = "他看到 **notice** (通知)，填了 **application** (申请)。"
    assert check_target_coverage(content, ["notice", "application"]) == []


def test_out_of_vocab_allows_curriculum():
    idx = CurriculumVocabIndex()
    idx.load_from_sets({"school", "friend"}, {"notice"}, set())
    out = find_out_of_vocab(
        "We go to school with a friend after the notice about xyzzyplugh.",
        target_words={"notice"},
        used_vocab=set(),
        index=idx,
    )
    assert "xyzzyplugh" in out
    assert "school" not in out
    assert "notice" not in out


def test_validate_soft_oov():
    idx = CurriculumVocabIndex()
    idx.load_from_sets(set(), set(), set())
    result = validate_chapter(
        content="他看到 **apple** (苹果) 和 banana。",
        target_words=["apple"],
        used_vocab=[],
        vocab_list=[{"word": "apple", "meaning": "苹果"}],
        index=idx,
    )
    # one unauthorized lemma → soft pass
    assert "banana" in result["out_of_vocab"]
    assert result["passed"] is True


def test_snapshot_and_chapter_persist():
    snap = store.get_or_create_snapshot(
        user_id=7, book_id="cet4_core", level_key="cet4", book_title="CET4"
    )
    assert snap["story_id"]
    assert snap["chapter_count"] == 0
    chapter = store.save_chapter(
        snapshot=snap,
        assign_date="2026-11-29",
        chapter_title="第一章",
        story_synopsis="发现申请表",
        content="正文 **notice** (通知)",
        en_script="They found a notice.",
        srt_subtitle=[],
        vocab_list=[{"word": "notice", "meaning": "通知"}],
        target_words=[{"word": "notice", "meaning": "通知"}],
        validation={"passed": True},
    )
    assert chapter["chapter_num"] == 1
    again = store.get_chapter_for_date(
        user_id=7, book_id="cet4_core", assign_date="2026-11-29"
    )
    assert again is not None
    assert again["chapter_title"] == "第一章"
    snap2 = store.get_or_create_snapshot(user_id=7, book_id="cet4_core")
    assert snap2["chapter_count"] == 1
    assert "notice" in snap2["used_vocab"]


def test_post_requires_auth():
    client = TestClient(app)
    res = client.post(
        "/api/learning/serial-chapters",
        json={"book_id": "cet4_core", "learned_words": []},
    )
    assert res.status_code == 401


def test_post_returns_cached_and_generated(monkeypatch):
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=42, email="serial@example.com"
    )
    client = TestClient(app)

    fake_book = {
        "id": "cet4_core",
        "title": "CET4",
        "examTag": "CET4",
        "words": [
            {"word": "notice", "gloss": "通知"},
            {"word": "application", "gloss": "申请"},
            {"word": "hiking", "gloss": "徒步"},
            {"word": "relax", "gloss": "放松"},
            {"word": "club", "gloss": "社团"},
            {"word": "window", "gloss": "窗户"},
            {"word": "file", "gloss": "文件"},
            {"word": "investigate", "gloss": "调查"},
        ],
    }

    async def fake_llm(system: str, user_msg: str) -> dict:
        return {
            "chapter_title": "被划掉的申请",
            "story_synopsis": "许知遥发现申请表被划掉。",
            "content": (
                "许知遥在布告栏看到 **notice** (通知)，决定提交 "
                "**application** (申请)。同学约他去 **hiking** (徒步) "
                "好让自己 **relax** (放松)。他们讨论社团 **club** (社团)。"
            ),
            "en_script": "They saw a notice and made an application.",
            "srt_subtitle": [],
            "vocab_list": [
                {"word": "notice", "meaning": "通知"},
                {"word": "application", "meaning": "申请"},
                {"word": "hiking", "meaning": "徒步"},
                {"word": "relax", "meaning": "放松"},
                {"word": "club", "meaning": "社团"},
            ],
        }

    try:
        with (
            patch(
                "app.routers.serial_chapters.load_book_json",
                return_value=fake_book,
            ),
            patch(
                "app.routers.serial_chapters._call_deepseek",
                new=AsyncMock(side_effect=fake_llm),
            ),
            patch(
                "app.routers.serial_chapters.resolve_deepseek",
                return_value={
                    "key": "test",
                    "base": "https://example.test/v1",
                    "model": "deepseek-chat",
                },
            ),
        ):
            res = client.post(
                "/api/learning/serial-chapters",
                json={
                    "book_id": "cet4_core",
                    "learned_words": [],
                    "daily_new_count": 5,
                    "assign_date": "2026-11-29",
                },
            )
            assert res.status_code == 200, res.text
            body = res.json()
            assert body["cached"] is False
            assert body["chapter_title"] == "被划掉的申请"
            assert "**notice**" in body["content"]
            assert body["validation"]["passed"] is True

            res2 = client.post(
                "/api/learning/serial-chapters",
                json={
                    "book_id": "cet4_core",
                    "learned_words": [],
                    "daily_new_count": 5,
                    "assign_date": "2026-11-29",
                },
            )
            assert res2.status_code == 200
            assert res2.json()["cached"] is True
            assert res2.json()["chapter_id"] == body["chapter_id"]
    finally:
        app.dependency_overrides.pop(get_current_user, None)
