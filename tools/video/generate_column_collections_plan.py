#!/usr/bin/env python3
"""Regenerate services/api/data/video_column_collections_plan.json.

Matrix: video column × CEFR(+零基础) × age band → exactly 5 pure-English
collection slots (bvid filled later).
"""

from __future__ import annotations

import json
from pathlib import Path

LEVELS = [
    {"id": "zero", "label": "零基础", "cefr": None, "ability_ids": ["beginner"]},
    {"id": "A1", "label": "A1", "cefr": "A1", "ability_ids": ["beginner", "unsure"]},
    {"id": "A2", "label": "A2", "cefr": "A2", "ability_ids": ["words", "unsure"]},
    {"id": "B1", "label": "B1", "cefr": "B1", "ability_ids": ["daily"]},
    {"id": "B2", "label": "B2", "cefr": "B2", "ability_ids": ["complex"]},
    {"id": "C1", "label": "C1", "cefr": "C1", "ability_ids": ["complex"]},
]

AGES = [
    {"id": "primary", "label": "小学"},
    {"id": "junior", "label": "初中"},
    {"id": "senior", "label": "高中"},
    {"id": "college", "label": "大学"},
    {"id": "adult", "label": "职场成人"},
]

COLUMNS = [
    {"id": "daily_pick", "kind": "curated", "title": "每日精选", "topic": "daily pick"},
    {"id": "for_you", "kind": "curated", "title": "为你推荐", "topic": "personalized english"},
    {"id": "interest_travel", "kind": "interest", "title": "旅行", "topic": "travel"},
    {"id": "interest_drama", "kind": "interest", "title": "影视", "topic": "movies drama"},
    {"id": "interest_games", "kind": "interest", "title": "游戏", "topic": "gaming"},
    {"id": "interest_campus", "kind": "interest", "title": "校园", "topic": "campus school"},
    {"id": "interest_business", "kind": "interest", "title": "职场", "topic": "business workplace"},
    {"id": "interest_tech", "kind": "interest", "title": "科技", "topic": "technology science"},
    {"id": "interest_daily", "kind": "interest", "title": "日常生活", "topic": "daily life"},
    {"id": "ted", "kind": "skill", "title": "TED / 演讲", "topic": "TED talk"},
    {"id": "oral", "kind": "skill", "title": "口语实战", "topic": "English speaking conversation"},
    {"id": "listening", "kind": "skill", "title": "听力精听", "topic": "English listening"},
    {"id": "pronunciation", "kind": "skill", "title": "发音音标", "topic": "English pronunciation IPA"},
    {"id": "exam", "kind": "skill", "title": "考试备考", "topic": "IELTS TOEFL exam listening"},
    {"id": "bilingual", "kind": "skill", "title": "双语精选", "topic": "bilingual English learning"},
]

AGE_FOR_LEVEL = {
    "zero": ["primary", "junior", "senior", "college", "adult"],
    "A1": ["primary", "junior", "senior", "college", "adult"],
    "A2": ["primary", "junior", "senior", "college", "adult"],
    "B1": ["junior", "senior", "college", "adult"],
    "B2": ["senior", "college", "adult"],
    "C1": ["college", "adult"],
}

AGE_TONE = {
    "primary": ("少儿", "kids children cartoon slow English"),
    "junior": ("初中", "teen middle school simple English"),
    "senior": ("高中", "high school teen English"),
    "college": ("大学", "university campus academic English"),
    "adult": ("成人", "adult professional English"),
}

LEVEL_TONE = {
    "zero": ("零基础启蒙", "absolute beginner alphabet phonics very slow"),
    "A1": ("入门 A1", "A1 beginner short sentences slow clear"),
    "A2": ("基础 A2", "A2 elementary everyday English"),
    "B1": ("进阶 B1", "B1 intermediate natural speech"),
    "B2": ("中高 B2", "B2 upper-intermediate authentic English"),
    "C1": ("高级 C1", "C1 advanced native-level English"),
}

SLOT_ROLES = [
    (1, "入门合集", "starter series"),
    (2, "精听合集", "intensive listening series"),
    (3, "跟读合集", "shadowing / speak-along series"),
    (4, "话题合集", "topic deep-dive series"),
    (5, "挑战合集", "challenge / stretch series"),
]


def allowed_ages(level_id: str, column_id: str) -> list[str]:
    ages = list(AGE_FOR_LEVEL[level_id])
    if column_id == "exam" and "primary" in ages:
        ages = [a for a in ages if a != "primary"]
    if column_id == "interest_business" and level_id in ("zero", "A1"):
        ages = [a for a in ages if a in ("senior", "college", "adult")]
    if column_id == "ted" and level_id in ("zero", "A1"):
        ages = [a for a in ages if a != "primary"]
    return ages


def make_slot(column: dict, level_id: str, age_id: str, slot: int, role_zh: str, role_en: str) -> dict:
    age_zh, age_en = AGE_TONE[age_id]
    lv_zh, lv_en = LEVEL_TONE[level_id]
    title_zh = f"{column['title']}·{lv_zh}·{age_zh}·{role_zh}"
    search = (
        f"{column['topic']} {role_en} {lv_en} {age_en} "
        f"English only original English spoken -中文解说 -翻译腔"
    )
    return {
        "slot": slot,
        "title_zh": title_zh,
        "role": role_zh,
        "spoken": "en",
        "pure_english": True,
        "bilibili_search": search.strip(),
        "seed_pages": "1-3",
        "bvid": None,
        "season_id": None,
        "cover_url": None,
        "status": "planned",
        "notes": "待选B站纯英文口播合集；口播必须为英语",
    }


def build() -> dict:
    cells: list[dict] = []
    for col in COLUMNS:
        for lv in LEVELS:
            for age_id in allowed_ages(lv["id"], col["id"]):
                cells.append(
                    {
                        "column_id": col["id"],
                        "column_title": col["title"],
                        "column_kind": col["kind"],
                        "level_id": lv["id"],
                        "level_label": lv["label"],
                        "age_id": age_id,
                        "age_label": next(a["label"] for a in AGES if a["id"] == age_id),
                        "collection_slots": 5,
                        "collections": [
                            make_slot(col, lv["id"], age_id, s, rz, re)
                            for s, rz, re in SLOT_ROLES
                        ],
                    }
                )
    return {
        "version": 1,
        "note": (
            "Fixed recommendation matrix: video column × CEFR(+零基础) × age band. "
            "Each cell has exactly 5 pure-English collection slots. "
            "bvid/season_id filled in a later curation pass; then ECS softsub seed."
        ),
        "rules": {
            "spoken_language": "en",
            "slots_per_cell": 5,
            "softsub": "precompute EN (+ZH if available) on ECS before App push",
            "level_from_ability": {
                "beginner": "zero",
                "words": "A2",
                "daily": "B1",
                "complex": "B2",
                "unsure": "A2",
            },
            "age_from_onboarding": "ageBandId",
            "resolve": (
                "Pick cell where column_id matches rail, level_id from ability "
                "(with zero for beginner), age_id from ageBandId; return 5 collections."
            ),
        },
        "levels": LEVELS,
        "ages": AGES,
        "columns": COLUMNS,
        "cells": cells,
        "stats": {
            "columns": len(COLUMNS),
            "levels": len(LEVELS),
            "ages": len(AGES),
            "cells": len(cells),
            "collection_slots_total": len(cells) * 5,
        },
    }


def _guard_deprecated() -> None:
    """2026-12-06：旧栏目口径已冻结，默认拒绝执行，避免再产出废弃 column_id。"""
    import sys

    if "--allow-deprecated" in sys.argv:
        return
    raise SystemExit(
        "该脚本对应旧 15 栏目口径，已标记 deprecated_readonly 并冻结新 column_id。\n"
        "新内容请写事实层标签，频道读时派生（见 docs/product/skill-driven-video-oss-ingest-prd.md）。\n"
        "确需复现历史结果时加 --allow-deprecated。"
    )


def main() -> None:
    _guard_deprecated()
    root = Path(__file__).resolve().parents[2]
    out = root / "services" / "api" / "data" / "video_column_collections_plan.json"
    catalog = build()
    out.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {out}")
    print(json.dumps(catalog["stats"], ensure_ascii=False))


if __name__ == "__main__":
    main()
