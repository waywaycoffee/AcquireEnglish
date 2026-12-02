#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""刷新 T-W1 中文线清单（all_books_catalog.csv / books_catalog.md）到真实完工状态。

判定：books/<file> 含「每词跨 ≥」= 新规则稿；否则 = 旧规则样例（无任务包）。
T-W2 纯英文 390 行保持原状不动。
"""
from __future__ import annotations
import csv
import io
import json
import pathlib
from collections import Counter, defaultdict

M = pathlib.Path(__file__).resolve().parent
IDX = json.load(open(M / "books_index.json", encoding="utf-8"))
BOOKS = M / "books"
NOVELS = IDX["novels"]


def is_new(file: str) -> bool:
    p = BOOKS / file
    return p.exists() and "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()


def seq_of(file: str) -> int:
    try:
        return int(file.split("_")[0])
    except ValueError:
        return 0


# ---------- 1. 更新 CSV ----------
csv_path = M / "all_books_catalog.csv"
rows = list(csv.DictReader(open(csv_path, encoding="utf-8-sig")))
fields = list(rows[0].keys())
meta = {n["file"]: n for n in NOVELS}
changed = 0
for r in rows:
    if not r["product_line"].startswith("T-W1"):
        continue
    n = meta.get(r["file"])
    if not n:
        continue
    if is_new(r["file"]):
        new_status = "新规则稿"
        nch, ncw, lvl = str(n["chapters"]), str(n["core_words"]), n.get("level") or ""
    else:
        new_status = "旧规则稿（无任务包）"
        nch, ncw, lvl = str(n["chapters"]), str(n["core_words"]), n.get("level") or ""
    if r["rule_status"] != new_status:
        changed += 1
    r["rule_status"], r["chapters"], r["core_words"], r["level"] = new_status, nch, ncw, lvl
with open(csv_path, "w", encoding="utf-8-sig", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields)
    w.writeheader()
    w.writerows(rows)
print(f"CSV 刷新完成，变更 {changed} 行")

# ---------- 2. 重写 MD ----------
cnt = Counter(n["genre"] for n in NOVELS)
genres = sorted(cnt, key=lambda g: (-cnt[g], g))
by = defaultdict(list)
for n in NOVELS:
    by[n["genre"]].append(n)

new_total = sum(1 for n in NOVELS if is_new(n["file"]))
old_list = [n for n in NOVELS if not is_new(n["file"])]

L = []
L.append("# T-W1 中英夹杂连载小说目录（121 部）")
L.append("")
L.append("> 与 `english_books_catalog.md`（T-W2 纯英文 390 部）合为本项目全部 **511 部**小说；")
L.append("> 机器可筛选版见 `all_books_catalog.csv`。")
L.append("")
L.append("规则状态：**%d 部新规则稿**（CEFR 分级 / 固定 8 章 / 每词跨 ≥7 章），"
         "**%d 部旧规则样例**（无任务包，保留原稿，按出现次数校验）。"
         % (new_total, len(old_list)))
L.append("")
L.append("## 总览")
L.append("")
L.append("| 题材 | 部数 | 新规则稿 | 旧规则样例 |")
L.append("|---|---:|---:|---:|")
for g in genres:
    items = by[g]
    nnew = sum(1 for n in items if is_new(n["file"]))
    L.append("| %s | %d | %d | %d |" % (g, len(items), nnew, len(items) - nnew))
L.append("| **合计** | **%d** | **%d** | **%d** |" % (len(NOVELS), new_total, len(old_list)))
L.append("")
L.append("## 按题材目录")
L.append("")
for g in genres:
    L.append("### %s（%d 部）" % (g, len(by[g])))
    L.append("")
    L.append("| # | 书名 | 词书 | 标签 | 章 | 核心词 | 级别 | 状态 | 文件 |")
    L.append("|---:|---|---|---|---:|---:|---|---|---|")
    for n in sorted(by[g], key=lambda x: seq_of(x["file"])):
        status = "新规则稿" if is_new(n["file"]) else "**旧规则样例**"
        lvl = n.get("level") or "—"
        L.append("| %d | %s | %s | %s | %d | %d | %s | %s | `%s` |" % (
            seq_of(n["file"]), n["novel_title"], n["book_title"], n.get("examTag") or "—",
            n["chapters"], n["core_words"], lvl, status, n["file"]))
    L.append("")
L.append("## 旧规则样例清单（%d 部，无任务包）" % len(old_list))
L.append("")
for n in sorted(old_list, key=lambda x: seq_of(x["file"])):
    L.append("- `%s` **%s**（%s / %s）" % (n["file"], n["novel_title"], n["genre"], n["book_title"]))
L.append("")
(M / "books_catalog.md").write_text("\n".join(L), encoding="utf-8")
print("MD 重写完成：新规则稿 %d / 旧样例 %d" % (new_total, len(old_list)))
