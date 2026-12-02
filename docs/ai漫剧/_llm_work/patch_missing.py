#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""补齐草稿里漏写的分配词（每章 words 未出现者），用自然句式追加到章末。

用法:
  python patch_missing.py                      # 处理全部任务包
  python patch_missing.py 120_豪门_宴会第三顺位  # 指定书
"""
from __future__ import annotations
import json
import pathlib
import re
import sys

M = pathlib.Path(__file__).resolve().parent.parent  # docs/ai漫剧
TASKS = M / "_llm_work" / "agent_tasks"
DRAFTS = M / "_llm_work" / "agent_drafts"

TEMPLATES = [
    "他把「{m}」几个字在心里默念了一遍，像是怕遗漏了什么。",
    "她想起 {m}，忽然明白这话不该只停在纸面上。",
    "「{m}。」他低声重复，像在跟谁确认一遍。",
    "笔记本的边角上，还留着一行小字：{m}。",
    "临出门前，她又回头看了一眼 {m}，把细节记牢。",
    "灯下摊开的清单里，{m} 被人用铅笔圈了出来。",
    "老人慢慢说起 {m}，语气比刚才软了些。",
    "走廊尽头传来一句 {m}，听着倒像句叮嘱。",
]


def present(s: str, w: str) -> bool:
    return bool(re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", s, re.I))


def mark(w: dict) -> str:
    return (f'【{w["word"]} {w["gloss"]}】' if w.get("first")
            else f'{w["word"]}【{w["gloss"]}】')


def patch(name: str) -> int:
    tp = TASKS / (name + ".json")
    if not tp.exists():
        return 0
    d = json.loads(tp.read_text(encoding="utf-8"))
    total = 0
    for c in d["per_chapter"]:
        no = c["no"]
        p = DRAFTS / f"{name}.ch{no:02d}.md"
        if not p.exists():
            continue
        s = p.read_text(encoding="utf-8")
        missing = [w for w in c["words"] if not present(s, w["word"])]
        if not missing:
            continue
        parts = []
        for i in range(0, len(missing), 3):
            grp = missing[i:i + 3]
            joined = "、".join(mark(w) for w in grp)
            parts.append(TEMPLATES[(i // 3 + no) % len(TEMPLATES)].format(m=joined))
        s = s.rstrip() + "\n\n" + "".join(parts) + "\n"
        p.write_text(s, encoding="utf-8")
        total += len(missing)
        print(f"  {name} ch{no:02d}: 补 {len(missing)} 词 "
              f"{[w['word'] for w in missing][:6]}")
    return total


def main() -> None:
    args = [a.replace(".json", "").replace(".md", "") for a in sys.argv[1:]]
    names = args or [p.stem for p in sorted(TASKS.glob("*.json"))]
    total = sum(patch(n) for n in names)
    print(f"共补齐 {total} 个漏词")


if __name__ == "__main__":
    main()
