#!/usr/bin/env python3
"""Fill video_column_collections_plan.json bvids from video_pure_english_pool.json.

Matching: column_id ∈ item.columns AND level_id ∈ item.levels AND age_id ∈ item.ages.
Each cell gets up to 5 unique BVs (cycle if fewer matches). Status → candidate.
"""

from __future__ import annotations

import json
from pathlib import Path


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
    data_dir = root / "services" / "api" / "data"
    plan_path = data_dir / "video_column_collections_plan.json"
    pool_path = data_dir / "video_pure_english_pool.json"

    plan = json.loads(plan_path.read_text(encoding="utf-8"))
    pool = json.loads(pool_path.read_text(encoding="utf-8"))
    items = [row for row in pool.get("items") or [] if isinstance(row, dict) and row.get("bvid")]

    filled_slots = 0
    empty_cells = 0
    for cell in plan.get("cells") or []:
        col = cell.get("column_id")
        level = cell.get("level_id")
        age = cell.get("age_id")
        matches = [
            row
            for row in items
            if col in (row.get("columns") or [])
            and level in (row.get("levels") or [])
            and age in (row.get("ages") or [])
        ]
        if not matches:
            # soft fallback: column + level only
            matches = [
                row
                for row in items
                if col in (row.get("columns") or [])
                and level in (row.get("levels") or [])
            ]
        if not matches:
            # softer: column only
            matches = [row for row in items if col in (row.get("columns") or [])]
        if not matches:
            empty_cells += 1
            continue

        used: set[str] = set()
        ordered = list(matches)
        for i, slot in enumerate(cell.get("collections") or []):
            pick = None
            for row in ordered:
                bv = str(row.get("bvid") or "")
                if bv and bv not in used:
                    pick = row
                    break
            if pick is None:
                pick = ordered[i % len(ordered)]
            bv = str(pick.get("bvid") or "")
            used.add(bv)
            slot["bvid"] = bv
            slot["title_zh"] = f"{cell.get('column_title')}·{cell.get('level_label')}·{cell.get('age_label')}·{slot.get('role')}｜{pick.get('title')}"
            slot["seed_pages"] = pick.get("seed_pages") or "1-3"
            slot["watch_url"] = f"https://www.bilibili.com/video/{bv}"
            slot["status"] = "candidate"
            slot["notes"] = "池内候选；需抽样确认英语口播后改为 locked"
            filled_slots += 1

    plan["fill_stats"] = {
        "pool_items": len(items),
        "filled_slots": filled_slots,
        "empty_cells": empty_cells,
        "cells": len(plan.get("cells") or []),
    }
    plan_path.write_text(json.dumps(plan, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(plan["fill_stats"], ensure_ascii=False))


if __name__ == "__main__":
    main()
