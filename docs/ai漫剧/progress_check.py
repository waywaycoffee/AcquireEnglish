#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""交接进度自检：扫描 batch_h_01..72，报告每批/每部的完成情况。

用法：
  python docs/ai漫剧/progress_check.py          # 人读输出
  python docs/ai漫剧/progress_check.py --json   # 机器可读输出
  python docs/ai漫剧/progress_check.py --batch 3  # 只看某批
"""
import argparse
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DRAFTS = os.path.join(HERE, "_llm_work", "agent_drafts")
TASKS = os.path.join(HERE, "_llm_work", "agent_tasks")
BATCHES = os.path.join(HERE, "_llm_work", "batches")
BOOKS = os.path.join(HERE, "books")
PROGRESS = os.path.join(HERE, "_llm_work", "handover_progress.json")
MIN_HAN = 1400


def done_set() -> set:
    """显式进度清单（books/ 里新旧稿并存，仅凭文件存在无法区分，必须用清单）。"""
    try:
        return set(json.load(open(PROGRESS, encoding="utf-8")).get("done", []))
    except Exception:
        return set()


def han_count(t: str) -> int:
    return len(re.findall(r"[\u4e00-\u9fff]", t))


def word_ok(txt: str, w: str) -> bool:
    return bool(re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", txt, re.I))


def book_status(task_path: str, done: set) -> str:
    """done=已登记完成 | drafts=runner新稿齐全待组装 | stale=旧稿(待重写) | partial=部分章 | none=未动"""
    import hashlib
    stem = os.path.basename(task_path).replace(".json", "")
    if stem in done:
        return "done"
    task_file = os.path.join(TASKS, stem + ".json")
    if not os.path.exists(task_file):
        return "no-task"
    try:
        task = json.load(open(task_file, encoding="utf-8"))
    except Exception:
        return "no-task"
    chapters = task.get("per_chapter", [])
    if not chapters:
        return "no-task"
    try:
        sigs = json.load(open(os.path.join(HERE, "_llm_work", "draft_signatures.json"),
                              encoding="utf-8")).get(stem, {})
    except Exception:
        sigs = {}
    ok, parts, signed = 0, [], 0
    for ch in chapters:
        p = os.path.join(DRAFTS, "%s.ch%02d.md" % (stem, ch["no"]))
        if not os.path.exists(p):
            continue
        txt = open(p, encoding="utf-8").read()
        if sigs.get(str(ch["no"])) == hashlib.sha1(txt.encode("utf-8")).hexdigest():
            signed += 1
        if han_count(txt) >= MIN_HAN and all(word_ok(txt, w["word"]) for w in ch.get("words", [])):
            ok += 1
            parts.append(txt)
    if ok == len(chapters) and signed == len(chapters):
        # 签名齐全的新稿，再过文学性检查才算"待组装"
        try:
            import check_literary as cl
            return "drafts" if cl.check("\n".join(parts)).get("verdict") == "PASS" else "stale"
        except Exception:
            return "drafts"
    return "stale" if ok or signed else ("partial" if ok else "none")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--batch", type=int, help="只看 batch_h_NN")
    ap.add_argument("--json", action="store_true", dest="as_json")
    args = ap.parse_args()

    files = sorted(glob.glob(os.path.join(BATCHES, "batch_h_*.txt")))
    if args.batch:
        files = [f for f in files if f.endswith("batch_h_%02d.txt" % args.batch)]
    if not files:
        print("未找到批次文件（batch_h_*.txt）")
        return

    result = {}
    next_batch = None
    done = done_set()
    for f in files:
        bn = int(re.search(r"batch_h_(\d+)\.txt$", f).group(1))
        with open(f, encoding="utf-8") as fh:
            tasks = [l.strip() for l in fh if l.strip()]
        stats = {"done": 0, "drafts": 0, "stale": 0, "partial": 0, "none": 0, "no-task": 0}
        detail = []
        for tp in tasks:
            st = book_status(tp, done)
            stats[st] = stats.get(st, 0) + 1
            if st != "done":
                detail.append("%s(%s)" % (os.path.basename(tp).replace(".json", ""), st))
        complete = stats["done"] == len(tasks)
        if not complete and next_batch is None:
            next_batch = bn
        result["batch_%02d" % bn] = {"total": len(tasks), **stats,
                                     "complete": complete, "unfinished": detail}

    if args.as_json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return

    total_books = sum(v["total"] for v in result.values())
    total_done = sum(v["done"] for v in result.values())
    for k, v in result.items():
        mark = "✅" if v["complete"] else "⬜"
        line = "%s %s: %d/%d 部完成" % (mark, k, v["done"], v["total"])
        if any(v.get(q) for q in ("drafts", "stale", "partial", "none", "no-task")):
            line += "（drafts %d / stale %d / partial %d / none %d%s）" % (
                v["drafts"], v.get("stale", 0), v["partial"], v["none"],
                " / no-task %d" % v["no-task"] if v.get("no-task") else "")
            if v["unfinished"]:
                line += " ← " + ", ".join(v["unfinished"][:6])
                if len(v["unfinished"]) > 6:
                    line += " 等%d部" % len(v["unfinished"])
        print(line)
    print("\n总计: %d/%d 部完成" % (total_done, total_books))
    if next_batch:
        print("下一个该跑的批次: --batch %d" % next_batch)
    else:
        print("全部批次完成！进入最终收尾（见 HANDOVER.md 第 7 节）")


if __name__ == "__main__":
    main()
