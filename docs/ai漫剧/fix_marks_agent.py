#!/usr/bin/env python3
"""统一草稿标注形态：全书首现用【word 释义】，其余用 word【释义】。

用法：
  python docs/ai漫剧/fix_marks_agent.py          # 全部草稿
  python docs/ai漫剧/fix_marks_agent.py 027_xxx.md
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TASK_DIR = HERE / "_llm_work" / "agent_tasks"
DRAFT_DIR = HERE / "_llm_work" / "agent_drafts"


def fix(name: str) -> int:
    name = name.replace(".json", "").replace(".md", "")
    task_path = TASK_DIR / f"{name}.json"
    if not task_path.exists():
        return 0
    task = json.loads(task_path.read_text(encoding="utf-8"))
    first_ch = {w["word"]: w["first_ch"] for w in task["all_words"]}
    gloss = {w["word"]: w["gloss"] for w in task["all_words"]}
    stem = name
    changed = 0
    for c in range(1, task["chapters"] + 1):
        p = DRAFT_DIR / f"{stem}.ch{c:02d}.md"
        if not p.exists():
            continue
        s = p.read_text(encoding="utf-8")
        orig = s

        def repl_full(m: re.Match) -> str:
            word = m.group(1).strip()
            g = m.group(2).strip()
            if word in first_ch and first_ch[word] != c and word in gloss:
                return f"{word}【{gloss[word]}】"
            return m.group(0)

        s = re.sub(r"【([a-zA-Z][a-zA-Z' ]*) ([^】]+)】", repl_full, s)

        def repl_short(m: re.Match) -> str:
            word = m.group(1).strip()
            if word in first_ch and first_ch[word] == c and word in gloss:
                return f"【{word} {gloss[word]}】"
            return m.group(0)

        s = re.sub(r"(?<![a-zA-Z【])([a-zA-Z][a-zA-Z' ]*)【[^】]+】", repl_short, s)

        if s != orig:
            p.write_text(s, encoding="utf-8")
            changed += 1
    return changed


def main() -> None:
    args = sys.argv[1:]
    if args:
        names = [a if a.endswith(".md") else a + ".md" for a in args]
    else:
        names = [p.name.replace(".json", ".md") for p in sorted(TASK_DIR.glob("*.json"))]
    total = 0
    for n in names:
        c = fix(n)
        if c:
            print(f"{n}: 修正 {c} 章")
            total += c
    print(f"共修正 {total} 章")


if __name__ == "__main__":
    main()
