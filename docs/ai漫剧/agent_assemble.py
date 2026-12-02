#!/usr/bin/env python3
"""Agent 驱动管线 - 步骤 3：组装草稿 + 校验 + 更新索引。

工作流：
  agent_prep.py 生成任务包 → WorkBuddy 混元模型写 8 章正文到 agent_drafts/
  → agent_assemble.py 组装成 books/*.md 并校验

草稿命名：<book>.ch01.md ... <book>.ch08.md（放在 _llm_work/agent_drafts/）
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from cefr import per_chapter_cap  # noqa: E402
from agent_prep import TASK_DIR, ART_DIR, load_index  # noqa: E402

BOOKS = HERE / "books"
INDEX = HERE / "books_index.json"


def count_in(text: str, w: str) -> int:
    return len(re.findall(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", text, re.I))


def assemble(name: str) -> dict:
    name = name.replace(".json", "").replace(".md", "")
    task_path = TASK_DIR / f"{name}.json"
    if not task_path.exists():
        return {"file": name, "ok": False, "msg": "无任务包"}
    task = json.loads(task_path.read_text(encoding="utf-8"))

    bodies = []
    for c in range(1, task["chapters"] + 1):
        p = ART_DIR / f"{name}.ch{c:02d}.md"
        if not p.exists():
            return {"file": name, "ok": False, "msg": f"缺第{c}章草稿"}
        bodies.append(p.read_text(encoding="utf-8").strip())

    errs = []
    cap = task["cap"]
    core = {w["word"] for w in task["all_words"]}
    chapter_sets = []
    for i, body in enumerate(bodies, 1):
        low = body.lower()
        present = {w for w in core if count_in(low, w)}
        chapter_sets.append(present)
        if len(present) > cap:
            errs.append(f"第{i}章 {len(present)}词 超上限{cap}")
    cross = {w: sum(1 for s in chapter_sets if w in s) for w in core}
    low_words = {w: n for w, n in cross.items() if n < task["repeat"]}
    if low_words:
        errs.append(f"{len(low_words)}词跨章不足: {dict(list(low_words.items())[:6])}")

    head = [
        f"# {task['genre']} · 《{task['novel_title']}》",
        "",
        f"> **词书**：{task['book_title']}｜**题材**：{task['genre']}｜**等级**：{task['level']}｜**结构**：LLM 重写稿",
        f"> **复现规则**：每词跨 ≥{task['repeat']} 章出现｜**章数**：{task['chapters']}｜**核心词**：{task['actual_words']}｜**每章上限**：{cap}",
        "",
    ]
    lines = list(head)
    for i, body in enumerate(bodies, 1):
        lines += [f"## 第{i}章", "", body, ""]
    lines += ["---", "### 词表", "", "| 单词 | 释义 | 首现章 | 跨章数 |", "|---|---|---|---|"]
    for w in task["all_words"]:
        lines.append(f"| {w['word']} | {w['gloss']} | 第{w['first_ch']}章 | {cross[w['word']]} |")
    occ_total = sum(cross.values())
    chars_total = sum(len(re.findall(r"[\u4e00-\u9fff]", b)) for b in bodies)
    lines += ["", f"**复现说明**：全书 {chars_total} 字，{occ_total} 次跨章词次，"
                  f"{task['actual_words']} 个核心词，最低 {min(cross.values())} 章。"
                  f"首现标注【word 中文】，复现标注 word【中文】；同章多次只算 1 次。"]

    out = BOOKS / f"{name}.md"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")

    idx = load_index()
    for nov in idx["novels"]:
        if nov["file"] == f"{name}.md":
            nov.update({"chapters": task["chapters"], "core_words": task["actual_words"],
                        "level": task["level"], "cross_chapter_min": min(cross.values())})
            break
    INDEX.write_text(json.dumps(idx, ensure_ascii=False, indent=2), encoding="utf-8")

    return {"file": name, "ok": not errs, "msg": "; ".join(errs) if errs else
            f"{task['actual_words']}词 | 每章≤{max(len(s) for s in chapter_sets)} | 跨章{min(cross.values())} | {chars_total}字"}


def main() -> None:
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return
    if args[0] == "--all":
        tasks = sorted(TASK_DIR.glob("*.json"))
        ok = fail = 0
        for t in tasks:
            r = assemble(t.name)
            flag = "OK " if r["ok"] else "FAIL"
            print(f"[{flag}] {r['file']} | {r['msg']}")
            ok += r["ok"]
            fail += not r["ok"]
        print(f"完成: {ok} OK / {fail} FAIL")
        return
    name = args[0]
    r = assemble(name)
    print(f"[{'OK' if r['ok'] else 'FAIL'}] {r['file']} | {r['msg']}")


if __name__ == "__main__":
    main()
