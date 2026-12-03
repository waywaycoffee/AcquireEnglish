#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""修复嵌套坏标注：【word【释义】 → 首现【word 释义】/复现 word【释义】。

fix_marks_agent.py 的 repl_short 带 (?<![...【]) 前置排除，恰好漏掉这种形态。
"""
from __future__ import annotations
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TASK_DIR = HERE / "_llm_work" / "agent_tasks"
DRAFT = HERE / "_llm_work" / "agent_drafts"
PAT = re.compile(r"【([a-zA-Z][a-zA-Z' -]*)【([^】]+)】")


def fix(name: str) -> int:
    name = name.replace(".json", "").replace(".md", "")
    tp = TASK_DIR / f"{name}.json"
    if not tp.exists():
        return 0
    t = json.loads(tp.read_text(encoding="utf-8"))
    first = {w["word"]: w["first_ch"] for w in t["all_words"]}
    gloss = {w["word"]: w["gloss"] for w in t["all_words"]}
    n = 0
    for c in range(1, t["chapters"] + 1):
        p = DRAFT / f"{name}.ch{c:02d}.md"
        if not p.exists():
            continue
        s = p.read_text(encoding="utf-8")
        orig = s

        def repl(m: re.Match) -> str:
            w = m.group(1).strip()
            zh = gloss.get(w, m.group(2).strip())
            if w in first and first[w] == c:
                return f"【{w} {zh}】"
            return f"{w}【{zh}】"

        s = PAT.sub(repl, s)
        if s != orig:
            p.write_text(s, encoding="utf-8")
            n += 1
    return n


def main() -> None:
    args = sys.argv[1:]
    names = args or [p.stem for p in sorted(TASK_DIR.glob("*.json"))]
    total = sum(fix(n) for n in names)
    print(f"修复嵌套标注 {total} 章")


if __name__ == "__main__":
    main()
