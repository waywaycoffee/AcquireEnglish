#!/usr/bin/env python3
"""修正超上限章：把「多余词」的标注替换为纯中文释义，保持正文通顺。

子代理有时会在本章多写 1-2 个不属于本章分配表的词，导致该章不同词数
超过 CEFR 上限。本脚本找出这些多余词，将其标注（word【释义】或
【word 释义】）以及裸英文替换为纯中文释义，正文读起来仍是通顺中文。

用法：
  python docs/ai漫剧/trim_excess.py            # 全部
  python docs/ai漫剧/trim_excess.py 004_xxx.md
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TASK_DIR = HERE / "_llm_work" / "agent_tasks"
DRAFT_DIR = HERE / "_llm_work" / "agent_drafts"


def trim(name: str) -> int:
    name = name.replace(".json", "").replace(".md", "")
    task_path = TASK_DIR / f"{name}.json"
    if not task_path.exists():
        return 0
    task = json.loads(task_path.read_text(encoding="utf-8"))
    core = {w["word"] for w in task["all_words"]}
    gloss = {w["word"]: w["gloss"] for w in task["all_words"]}
    stem = name
    fixed = 0
    for c in task["per_chapter"]:
        no = c["no"]
        p = DRAFT_DIR / f"{stem}.ch{no:02d}.md"
        if not p.exists():
            continue
        assigned = {w["word"] for w in c["words"]}
        s = p.read_text(encoding="utf-8")
        orig = s

        present = {w for w in core if re.search(r"(?<![a-zA-Z])" + re.escape(w) + r"(?![a-zA-Z])", s, re.I)}
        excess = present - assigned
        if not excess:
            continue
        for w in excess:
            g = gloss.get(w, "") or "意思"
            # 【word 释义】 -> 释义 ； word【释义】 -> 释义
            s = re.sub(r"【" + re.escape(w) + r"\s+[^】]*】", g, s)
            s = re.sub(r"(?<![a-zA-Z【])" + re.escape(w) + r"【[^】]*】", g, s)
            # 裸英文（无标注）-> 中文释义，避免正文出现无标注英文
            s = re.sub(r"(?<![a-zA-Z])" + re.escape(w) + r"(?![a-zA-Z])", g, s, flags=re.I)
        if s != orig:
            p.write_text(s, encoding="utf-8")
            fixed += 1
            print(f"  {stem} ch{no:02d}: 去除多余标注 {sorted(excess)}")
    return fixed


def main() -> None:
    args = sys.argv[1:]
    if args:
        names = [a if a.endswith(".md") else a + ".md" for a in args]
    else:
        names = [p.name for p in sorted(TASK_DIR.glob("*.json"))]
    total = 0
    for n in names:
        total += trim(n)
    print(f"共修正 {total} 章")


if __name__ == "__main__":
    main()
