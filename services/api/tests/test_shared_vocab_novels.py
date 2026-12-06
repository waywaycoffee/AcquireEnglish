"""Shared vocab novel store + density/tier helpers (定稿版 v1.0)."""

from __future__ import annotations

import asyncio
import math
from pathlib import Path

from app.routers import shared_vocab_novels as router
from app.services import shared_vocab_novel_store as store
from app.services.vocab_novel_prompts import (
    GENRE_IDS,
    GENRES,
    PLOT_STRUCTURE_IDS,
    batch_chapter_count,
    pick_density_tier,
    resolve_density_plan,
    words_per_chapter_needed,
)


def test_genre_catalog_matches_doc():
    assert len(GENRES) == 11
    for gid in (
        "末世",
        "穿越",
        "都市",
        "职场",
        "校园",
        "商战",
        "修仙",
        "逆袭",
        "重生",
        "悬疑",
        "豪门",
    ):
        assert gid in GENRE_IDS
    assert "种田" not in GENRE_IDS
    assert "法医刑侦" not in GENRE_IDS  # 2026-12 收敛
    assert "古言宅斗" not in GENRE_IDS  # removed; use 古风古言
    assert "常规连载" in PLOT_STRUCTURE_IDS
    assert "全局埋底反转" in PLOT_STRUCTURE_IDS
    assert "多层连环反转" in PLOT_STRUCTURE_IDS


def test_density_tier_mapping():
    assert pick_density_tier(10) == 1
    assert pick_density_tier(13) == 2  # between 1–2 → higher
    assert pick_density_tier(18) == 2
    assert pick_density_tier(22) == 3
    assert pick_density_tier(40) == 4
    assert pick_density_tier(60) == 5
    assert pick_density_tier(80) == 5  # never exceed tier 5


def test_resolve_density_plan_small_book():
    plan = resolve_density_plan(1000, daily_chapters=10)
    assert plan["chapter_lemma_capacity"] == 100
    assert plan["min_exposure_target"] == 7
    # 1000×7/100 = 70 chapters
    assert plan["planned_chapters"] == 70
    assert plan["daily_chapters"] == 10
    batch = batch_chapter_count(plan["planned_chapters"])
    assert 1 <= batch <= 6


def test_gaokao_plan_dense_7x_not_thousands():
    # 高考核心 ≈ 4208 lemmas → ceil(4208×7/100)=295 章，不是 1000+/2000+。
    plan = resolve_density_plan(4208, daily_chapters=10)
    assert plan["planned_chapters"] == math.ceil(4208 * 7 / 100)
    assert plan["planned_chapters"] == 295
    assert plan["chapter_lemma_capacity"] == 100
    assert plan["min_exposure_target"] == 7
    assert plan["words_per_chapter"] == round(4208 / 295)
    assert plan["recurrence_slots"] == 100 - plan["words_per_chapter"]
    assert plan["daily_chapters"] == 10
    assert plan["target_days"] == math.ceil(295 / 10)


def test_words_per_chapter_needed():
    assert words_per_chapter_needed(1000, daily_chapters=10, target_days=25) == 1000 / 250


def test_claim_reclaims_stale_generating(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared_stale.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    novel, _ = store.enqueue_novel(
        book_id="gaokao_core",
        genre="职场",
        book_title="高考核心",
        created_by_user_id=1,
        target_chapters=6,
    )
    claimed = store.claim_for_generation(novel["novel_id"])
    assert claimed is not None
    # Fresh generating cannot be double-claimed.
    assert store.claim_for_generation(novel["novel_id"]) is None
    # Make it stale, then reclaim and continue from saved chapter progress.
    with store._LOCK:
        conn = store._connect()
        try:
            conn.execute(
                "UPDATE shared_novels SET updated_at=?, chapter_count=? WHERE novel_id=?",
                (0.0, 4, novel["novel_id"]),
            )
            conn.commit()
        finally:
            conn.close()
    resumable = store.list_resumable_novels(stale_after=30)
    assert any(n["novel_id"] == novel["novel_id"] for n in resumable)
    resumed = store.claim_for_generation(novel["novel_id"], stale_after=30)
    assert resumed is not None
    assert resumed["status"] == store.STATUS_GENERATING
    assert resumed["chapter_count"] == 4
    # Fresh heartbeat after reclaim → not listed as stale anymore.
    assert not any(
        n["novel_id"] == novel["novel_id"]
        for n in store.list_resumable_novels(stale_after=30)
    )


def test_expand_ready_short_of_plan(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared_expand.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    novel, _ = store.enqueue_novel(
        book_id="gaokao_core",
        genre="职场",
        book_title="高考核心",
        created_by_user_id=1,
        target_chapters=6,
        planned_chapters=241,
    )
    store.claim_for_generation(novel["novel_id"])
    store.save_chapter(
        novel_id=novel["novel_id"],
        chapter_num=1,
        chapter_title="第1章",
        highlight="",
        story_synopsis="s",
        content="hello world ambition contract something longer text here ok.",
        vocab_list=[{"word": "ambition", "meaning": "野心"}],
        target_words=[{"word": "ambition", "meaning": "野心"}],
        validation={"passed": True},
        used_vocab=["ambition"],
        exposure={"ambition": 1},
        first_seen={"ambition": 1},
    )
    # Pretend first batch finished at 6/6 while plan is 241.
    with store._LOCK:
        conn = store._connect()
        try:
            conn.execute(
                """
                UPDATE shared_novels
                SET status=?, chapter_count=6, target_chapters=6, planned_chapters=241
                WHERE novel_id=?
                """,
                (store.STATUS_READY, novel["novel_id"]),
            )
            conn.commit()
        finally:
            conn.close()
    expanded = store.expand_target_if_needed(
        novel["novel_id"],
        target_chapters=241,
        planned_chapters=241,
    )
    assert expanded is not None
    assert expanded["status"] == store.STATUS_PENDING
    assert expanded["target_chapters"] == 241
    assert store.goal_chapter_count(expanded) == 241


def test_enqueue_idempotent_ready(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    n1, created1 = store.enqueue_novel(
        book_id="cet4-demo",
        genre="校园",
        book_title="四级核心",
        created_by_user_id=1,
        target_chapters=2,
        planned_chapters=35,
        density_tier=3,
        plot_structure="常规连载",
    )
    assert created1
    assert n1["status"] == store.STATUS_PENDING
    assert n1["density_tier"] == 3
    assert n1["planned_chapters"] == 35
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


def test_save_chapter_exposure_and_cliffhanger(tmp_path: Path, monkeypatch):
    db = tmp_path / "shared2.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    novel, _ = store.enqueue_novel(
        book_id="b1",
        genre="都市",
        book_title="Book",
        created_by_user_id=9,
        target_chapters=2,
        density_tier=2,
        known_words=["the", "apple"],
    )
    claimed = store.claim_for_generation(novel["novel_id"])
    assert claimed is not None
    assert "apple" in claimed["known_words"]
    store.save_chapter(
        novel_id=novel["novel_id"],
        chapter_num=1,
        chapter_title="第1章",
        highlight="钩子",
        story_synopsis="概要",
        content="他用 ambition 改变了命运，却被一份 contract 绊住脚步。",
        vocab_list=[
            {
                "word": "ambition",
                "pos": "n.",
                "meaning": "野心",
                "chapter_count": 1,
                "exposure_count": 1,
            },
            {
                "word": "contract",
                "pos": "n.",
                "meaning": "合同",
                "chapter_count": 1,
                "exposure_count": 1,
            },
        ],
        target_words=[
            {"word": "ambition", "meaning": "野心"},
            {"word": "contract", "meaning": "合同"},
        ],
        validation={"passed": True},
        used_vocab=["ambition", "contract"],
        exposure={"ambition": 1, "contract": 1},
        first_seen={"ambition": 1, "contract": 1},
        cliffhanger="合同背后还有第二页签名",
    )
    store.mark_ready(novel["novel_id"])
    chapters = store.list_chapters(novel["novel_id"])
    assert len(chapters) == 1
    assert chapters[0]["cliffhanger"].startswith("合同")
    refreshed = store.get_novel_by_id(novel["novel_id"])
    assert refreshed is not None
    assert refreshed["exposure"]["ambition"] == 1
    assert refreshed["last_cliffhanger"].startswith("合同")


def test_normalize_payload_keeps_bare_english_lemmas():
    payload = {
        "chapter_title": "第1章",
        "highlight": "亮点",
        "content": "他带着 【ambition 野心】 走进会议室，四周忽然安静下来，所有人都盯着那份尚未签字的文件。",
        "vocab_list": [
            {
                "word": "ambition",
                "pos": "n.",
                "meaning": "野心",
                "chapter_count": 1,
                "exposure_count": 1,
            }
        ],
        "cliffhanger": "门外有人敲门",
        "story_synopsis": "开局",
    }
    out = router._normalize_payload(
        payload, [{"word": "ambition", "meaning": "野心"}]
    )
    assert out is not None
    assert "【" not in out["content"]
    assert "野心" not in out["content"]
    assert "ambition" in out["content"]
    assert out["cliffhanger"] == "门外有人敲门"
    assert out["vocab_list"][0]["pos"] == "n."
    assert router._missing_target_lemmas(
        out["content"], [{"word": "ambition", "meaning": "野心"}]
    ) == []


def test_parse_format_b_text():
    text = """第2章｜本章亮点：【会议室暗流】
正文：
林夏推开玻璃门，把那份 contract 拍在桌上，语气平静却带着 ambition。

本章词表（每行一条，格式：原形 / 词性 / 中文释义 / 本章出现次数 / 累计曝光次数）：
contract / n. / 合同 / 1 / 2
ambition / n. / 野心 / 1 / 3
本章悬念：【对面经理忽然笑了】
"""
    parsed = router._parse_format_b_text(text)
    assert parsed is not None
    assert parsed["chapter_num"] == 2
    assert "contract" in parsed["content"]
    assert len(parsed["vocab_list"]) == 2
    assert parsed["vocab_list"][0]["exposure_count"] == 2
    assert "忽然笑了" in parsed["cliffhanger"]


def test_lemma_occurrences_span_chapters(tmp_path: Path, monkeypatch):
    db = tmp_path / "lemma_occ.sqlite3"
    monkeypatch.setattr(store, "_db_path", lambda: db)
    novel, _ = store.enqueue_novel(
        book_id="gaokao-lemma",
        genre="都市",
        book_title="出现位置",
        created_by_user_id=1,
        target_chapters=3,
        density_tier=2,
    )
    store.save_chapter(
        novel_id=novel["novel_id"],
        chapter_num=1,
        chapter_title="第1章",
        highlight="",
        story_synopsis="",
        content="清晨的 ambition 把他叫醒，窗外仍下着雨。",
        vocab_list=[{"word": "ambition", "meaning": "野心", "pos": "n."}],
        target_words=[{"word": "ambition", "meaning": "野心"}],
        validation={"passed": True},
        used_vocab=["ambition"],
        exposure={"ambition": 1},
        first_seen={"ambition": 1},
    )
    store.save_chapter(
        novel_id=novel["novel_id"],
        chapter_num=2,
        chapter_title="第2章",
        highlight="",
        story_synopsis="",
        content="谈判桌上，ambition 再次抬头，合同却仍未签下。",
        vocab_list=[{"word": "ambition", "meaning": "野心", "pos": "n."}],
        target_words=[{"word": "ambition", "meaning": "野心"}],
        validation={"passed": True},
        used_vocab=["ambition"],
        exposure={"ambition": 2},
        first_seen={"ambition": 1},
    )
    payload = router._lemma_occurrences_in_novel(
        novel["novel_id"],
        "ambition",
        exposure={"ambition": 2},
    )
    assert payload["occurrence_count"] == 2
    assert payload["chapter_count"] == 2
    assert payload["meaning"] == "野心"
    assert payload["occurrences"][0]["chapter_num"] == 1
    assert "ambition" in payload["occurrences"][0]["snippet"].lower()
    assert payload["occurrences"][1]["chapter_num"] == 2


def test_resume_stale_shared_novels_respects_ttl(monkeypatch):
    # Exercises the legacy resume path; opt in explicitly (off by default).
    monkeypatch.setenv("AE_ENABLE_NOVEL_WRITING", "1")
    calls = {"n": 0}

    def fake_list():
        calls["n"] += 1
        return []

    monkeypatch.setattr(store, "list_resumable_novels", fake_list)
    router._resume_last_at = 0.0
    assert asyncio.run(router.resume_stale_shared_novels(force=True)) == 0
    assert calls["n"] == 1
    assert asyncio.run(router.resume_stale_shared_novels()) == 0
    assert calls["n"] == 1  # TTL short-circuits second poll
    assert asyncio.run(router.resume_stale_shared_novels(force=True)) == 0
    assert calls["n"] == 2
