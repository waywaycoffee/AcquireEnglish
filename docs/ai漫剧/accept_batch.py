#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""批次验收入库：独立核查子代理草稿 → 组装进 books/ → 登记进度。

用法：
  python docs/ai漫剧/accept_batch.py --batch 1            # 验收 batch_h_01
  python docs/ai漫剧/accept_batch.py --books 020_重生_再见的人,023_商战_资金链真相
  python docs/ai漫剧/accept_batch.py --batch 1 --dry-run  # 只检查不入库

验收标准（与子代理指令一致）：
  ① 8 章齐全、每章 ≥1400 汉字、该章 words 全覆盖
  ② check_literary 判 PASS（无清单/高密度/排比/空洞/跨章重复）
  ③ 组装后成稿复核文学性仍 PASS
成功后自动登记 handover_progress.json，并打印建议 git add 的文件列表。
"""
import argparse
import contextlib
import glob
import io
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "_llm_work"))

DRAFTS = os.path.join(HERE, "_llm_work", "agent_drafts")
TASKS = os.path.join(HERE, "_llm_work", "agent_tasks")
BATCHES = os.path.join(HERE, "_llm_work", "batches")
BOOKS = os.path.join(HERE, "books")
PROGRESS = os.path.join(HERE, "_llm_work", "handover_progress.json")
MIN_HAN = 1400


def han_count(t: str) -> int:
    return len(re.findall(r"[\u4e00-\u9fff]", t))


def word_ok(txt: str, w: str) -> bool:
    return bool(re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", txt, re.I))


def check_book(stem: str):
    """返回 (ok, 详情文本)"""
    taskp = os.path.join(TASKS, stem + ".json")
    if not os.path.exists(taskp):
        return False, "无任务包"
    task = json.load(open(taskp, encoding="utf-8"))
    chapters = task.get("per_chapter", [])
    if len(chapters) != 8:
        return False, "章节数 %d≠8" % len(chapters)
    issues, parts, hans = [], [], []
    for ch in chapters:
        p = os.path.join(DRAFTS, "%s.ch%02d.md" % (stem, ch["no"]))
        if not os.path.exists(p):
            issues.append("缺ch%02d" % ch["no"])
            continue
        txt = open(p, encoding="utf-8").read()
        h = han_count(txt)
        hans.append(h)
        if h < MIN_HAN:
            issues.append("ch%02d汉字%d" % (ch["no"], h))
        miss = [w["word"] for w in ch["words"] if not word_ok(txt, w["word"])]
        if miss:
            issues.append("ch%02d漏词%d:%s" % (ch["no"], len(miss), ",".join(miss[:3])))
        parts.append(txt)
    if len(parts) != 8:
        return False, "草稿章数不足 (%s) %s" % (len(parts), issues[:4])
    try:
        import check_literary as cl
        r = cl.check("\n".join(parts))
    except Exception as e:
        return False, "文学性检查失败 %s" % e
    if r.get("verdict") != "PASS":
        issues.append("文学%s(清单%d/高密%d/排比%d/空洞%d/重复%d)" % (
            r.get("verdict"), r.get("real_list", 0), r.get("hi_lines", 0),
            r.get("parallel", 0), r.get("hollow", 0), r.get("dup_sents", 0)))
    detail = "汉字%d-%d %s" % (min(hans), max(hans), "清单0/高密0" if r.get("verdict") == "PASS" else "")
    return (not issues), (detail if not issues else "; ".join(issues[:6]))


def assemble(stem: str) -> bool:
    from fix_nested import fix as f_nested
    from fix_marks_agent import fix as f_marks
    from agent_assemble import assemble as do_assemble
    with contextlib.redirect_stdout(io.StringIO()):
        f_nested(stem)
        f_marks(stem)
        r = do_assemble(stem)
    return bool(r.get("ok"))


def mark_done(stem: str) -> None:
    try:
        data = json.load(open(PROGRESS, encoding="utf-8"))
    except Exception:
        data = {"note": "融入式重写已完成的书", "done": []}
    if stem not in data["done"]:
        data["done"].append(stem)
        with open(PROGRESS, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--batch", type=int, help="batch_h_NN")
    ap.add_argument("--books", help="逗号分隔的书名")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    if not args.batch and not args.books:
        ap.error("需要 --batch 或 --books")

    if args.batch:
        bf = os.path.join(BATCHES, "batch_h_%02d.txt" % args.batch)
        stems = [os.path.basename(l.strip()).replace(".json", "")
                 for l in open(bf, encoding="utf-8") if l.strip()]
    else:
        stems = [s.strip() for s in args.books.split(",") if s.strip()]

    passed, failed = [], []
    print("=== 验收 %d 部 ===" % len(stems))
    for s in stems:
        ok, detail = check_book(s)
        print("  %-28s %s | %s" % (s, "PASS" if ok else "FAIL", detail))
        (passed if ok else failed).append(s)

    staged = []
    if passed and not args.dry_run:
        print("\n=== 组装 %d 部 ===" % len(passed))
        import check_literary as cl
        for s in passed:
            ok = assemble(s)
            print("  %-28s %s" % (s, "OK" if ok else "FAIL"))
            if not ok:
                failed.append(s)
                continue
            txt = open(os.path.join(BOOKS, s + ".md"), encoding="utf-8").read()
            v = cl.check(txt).get("verdict")
            print("    成稿文学性:", v)
            if v != "PASS":
                failed.append(s)
                continue
            mark_done(s)
            staged.append(os.path.join("books", s + ".md"))
    if failed:
        print("\n未通过 %d 部: %s" % (len(failed), ", ".join(failed)))
    if staged:
        print("\n建议 git add:")
        print("git add " + " ".join('"docs/ai漫剧/%s"' % p for p in staged)
              + ' "docs/ai漫剧/books_index.json" "docs/ai漫剧/_llm_work/handover_progress.json"')
    print("\n完成后运行: python docs/ai漫剧/verify.py（须 0 error / ALL PASS）")


if __name__ == "__main__":
    main()
