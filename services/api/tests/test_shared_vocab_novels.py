"""Shared vocab novel store + catalog enqueue idempotency."""

from __future__ import annotations

import tempfile
from pathlib import Path
from unittest.mock import patch

from app.services import shared_vocab_novel_store as store
from app.services.vocab_novel_prompts import GENRE_IDS, GENRES


def test_genre_catalog_nonempty():
    assert len(GENRES) >= 10
    assert "校园" in GENRE_IDS
    assert "都市" in GENRE_IDS


def test_enqueue_idempotent_ready(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared.sqlite3"
    monkeypatch.setattr(
        store,
        "_db_path",
        lambda: db,
    )
    n1, created1 = store.enqueue_novel(
        book_id="cet4-demo",
        genre="校园",
        book_title="四级核心",
        created_by_user_id=1,
        target_chapters=2,
    )
    assert created1
    assert n1["status"] == store.STATUS_PENDING
    store.mark_ready(n1["novel_id"])
    n2, created2 = store.enqueue_novel(
        book_id="cet4-demo",
        genre="校园",
        book_title="四级核心",
        created_by_user_id=2,
    )
    assert not created2
    assert n2["novel_id"] == n1["novel_id"]
    assert n2["status"] == store.STATUS_READY


def test_save_chapter_and_list(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared2.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    novel, _ = store.enqueue_novel(
        book_id="b1",
        genre="都市",
        book_title="Book",
        created_by_user_id=9,
        target_chapters=2,
    )
    claimed = store.claim_for_generation(novel["novel_id"])
    assert claimed is not None
    store.save_chapter(
        novel_id=novel["novel_id"],
        chapter_num=1,
        chapter_title="开篇",
        highlight="钩子",
        story_synopsis="概要",
        content="他用 **ambition** (野心) 改变了命运。",
        vocab_list=[{"word": "ambition", "meaning": "野心"}],
        target_words=[{"word": "ambition", "meaning": "野心"}],
        validation={"passed": True},
        used_vocab=["ambition"],
    )
    store.mark_ready(novel["novel_id"])
    chapters = store.list_chapters(novel["novel_id"])
    assert len(chapters) == 1
    assert chapters[0]["chapter_title"] == "开篇"
    catalog = store.list_novels_for_book("b1")
    assert catalog[0]["status"] == store.STATUS_READY
