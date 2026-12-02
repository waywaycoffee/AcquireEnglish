#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 agent_tasks 里尚未注册的部同步进 books_index.json（供 verify.py 遍历）。"""
from __future__ import annotations
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
WORK = HERE / "_llm_work"
TASK_DIR = WORK / "agent_tasks"
INDEX = HERE / "books_index.json"


def main() -> None:
    idx = json.loads(INDEX.read_text(encoding="utf-8"))
    novels = idx["novels"]
    have = {n["file"] for n in novels}
    examtag = {}
    for n in novels:
        examtag.setdefault(n["book_id"], n.get("examTag") or "")

    added = 0
    for p in sorted(TASK_DIR.glob("*.json")):
        t = json.loads(p.read_text(encoding="utf-8"))
        f = t.get("file")
        if not f or f in have:
            continue
        novels.append({
            "book_id": t["book_id"],
            "book_title": t.get("book_title", ""),
            "examTag": examtag.get(t["book_id"], ""),
            "genre": t["genre"],
            "novel_title": t.get("novel_title", ""),
            "chapters": t.get("chapters", 8),
            "core_words": t.get("actual_words", 0),
            "total_occurrences": 7 * t.get("actual_words", 0),
            "min_occurrence": 7,
            "file": f,
            "level": t.get("level", ""),
            "cross_chapter_min": 7,
        })
        have.add(f)
        added += 1

    novels.sort(key=lambda n: n["file"])
    idx["novels"] = novels
    idx["total_books"] = len(novels)
    INDEX.write_text(json.dumps(idx, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"新增注册 {added} 部，索引总数 {len(novels)}")


if __name__ == "__main__":
    main()
