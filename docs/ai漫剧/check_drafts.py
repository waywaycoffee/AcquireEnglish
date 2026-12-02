#!/usr/bin/env python3
"""校验 agent_drafts 里的草稿：每章必用词齐全、标注形态正确、字数达标、跨章数达标。

用法：
  python docs/ai漫剧/check_drafts.py              # 校验全部
  python docs/ai漫剧/check_drafts.py 008_xxx.md   # 校验单本
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TASK_DIR = HERE / "_llm_work" / "agent_tasks"
DRAFT_DIR = HERE / "_llm_work" / "agent_drafts"


def count_in(text: str, w: str) -> int:
    return len(re.findall(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", text, re.I))


def check(name: str) -> dict:
    name = name.replace(".json", "").replace(".md", "")
    task_path = TASK_DIR / f"{name}.json"
    if not task_path.exists():
        return {"file": name, "ok": False, "msg": "无任务包"}
    task = json.loads(task_path.read_text(encoding="utf-8"))
    stem = name
    errs = []
    for c in task["per_chapter"]:
        no = c["no"]
        p = DRAFT_DIR / f"{stem}.ch{no:02d}.md"
        if not p.exists():
            errs.append(f"ch{no:02d} 缺文件")
            continue
        body = p.read_text(encoding="utf-8")
        nchar = len(re.findall(r"[\u4e00-\u9fff]", body))
        if nchar < 1200:
            errs.append(f"ch{no:02d} 仅{nchar}字")
        for w in c["words"]:
            word = w["word"]
            if count_in(body, word) == 0:
                errs.append(f"ch{no:02d} 缺词 {word}")
            mark = w["mark"]
            if mark not in body:
                errs.append(f"ch{no:02d} 标注不符 {mark[:24]}")
    # 跨章校验：每个词应在 >= repeat 个不同章出现
    all_ch = []
    for c in range(1, task["chapters"] + 1):
        pf = DRAFT_DIR / f"{stem}.ch{c:02d}.md"
        all_ch.append(pf.read_text(encoding="utf-8") if pf.exists() else "")
    repeat = task.get("repeat", 7)
    short = []
    for w in task["all_words"]:
        word = w["word"]
        n = sum(1 for body in all_ch if count_in(body, word))
        if n < repeat:
            short.append(f"{word}({n})")
    if short:
        errs.append(f"{len(short)}词跨章不足: " + " ".join(short[:10]))

    return {"file": name, "ok": not errs, "msg": "; ".join(errs[:8]) if errs else "全部达标"}


def main() -> None:
    args = sys.argv[1:]
    if args and not args[0].startswith("--"):
        names = [a if a.endswith(".md") else a + ".md" for a in args]
    else:
        names = [p.name.replace(".json", ".md") for p in sorted(TASK_DIR.glob("*.json"))]
    ok = fail = 0
    for n in names:
        r = check(n)
        if r["ok"]:
            ok += 1
        else:
            fail += 1
            print(f"[FAIL] {r['file']}: {r['msg']}")
    print(f"校验完成: {ok} OK / {fail} FAIL (共{len(names)})")


if __name__ == "__main__":
    main()
