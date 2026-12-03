#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""刷新 T-W1 中文线清单（all_books_catalog.csv / books_catalog.md）到真实完工状态。

判定：books/<file> 含「每词跨」= 新规则稿；否则 = 旧规则样例（无任务包）。
- 已存在的 T-W1 行：更新状态/章数/核心词/级别
- books_index 中尚未登记的部：追加为新行
- T-W2 纯英文 390 行保持原状不动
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
EN_BOOKS = 390  # T-W2 纯英文


def is_new(file: str) -> bool:
    p = BOOKS / file
    return p.exists() and "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()


def seq_of(file: str) -> int:
    try:
        return int(file.split("_")[0])
    except ValueError:
        return 0


def status_of(n: dict) -> str:
    return "新规则稿" if is_new(n["file"]) else "旧规则稿（无任务包）"


# ---------- 1. 更新 + 追加 CSV ----------
csv_path = M / "all_books_catalog.csv"
rows = list(csv.DictReader(open(csv_path, encoding="utf-8-sig")))
fields = list(rows[0].keys())
seen = set()
changed = 0
for r in rows:
    if not r["product_line"].startswith("T-W1"):
        continue
    seen.add(r["file"])
    n = next((x for x in NOVELS if x["file"] == r["file"]), None)
    if not n:
        continue
    ns = status_of(n)
    if r["rule_status"] != ns:
        changed += 1
    r["rule_status"] = ns
    r["chapters"] = str(n["chapters"])
    r["core_words"] = str(n["core_words"])
    r["level"] = n.get("level") or ""

added = 0
for n in sorted(NOVELS, key=lambda x: x["file"]):
    if n["file"] in seen:
        continue
    rows.append({
        "product_line": "T-W1 中英夹杂",
        "seq": str(seq_of(n["file"])),
        "novel_title": n["novel_title"],
        "genre": n["genre"],
        "theme_tw2": "",
        "book_title": n.get("book_title", ""),
        "exam_tag": n.get("examTag") or "",
        "level": n.get("level") or "",
        "chapters": str(n["chapters"]),
        "core_words": str(n["core_words"]),
        "rule_status": status_of(n),
        "file": n["file"],
    })
    added += 1
with open(csv_path, "w", encoding="utf-8-sig", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields)
    w.writeheader()
    w.writerows(rows)
print(f"CSV 刷新完成，变更 {changed} 行、追加 {added} 行，总计 {len(rows)} 行")

# ---------- 2. 重写 MD ----------
cnt = Counter(n["genre"] for n in NOVELS)
genres = sorted(cnt, key=lambda g: (-cnt[g], g))
by = defaultdict(list)
for n in NOVELS:
    by[n["genre"]].append(n)

new_total = sum(1 for n in NOVELS if is_new(n["file"]))
old_list = [n for n in NOVELS if not is_new(n["file"])]
total_all = len(NOVELS) + EN_BOOKS

L = []
L.append("# T-W1 中英夹杂连载小说目录（%d 部）" % len(NOVELS))
L.append("")
L.append("> 与 `english_books_catalog.md`（T-W2 纯英文 %d 部）合为本项目全部 **%d 部**小说；"
         % (EN_BOOKS, total_all))
L.append("> 机器可筛选版见 `all_books_catalog.csv`。")
L.append("")
L.append("规则状态：**%d 部新规则稿**（CEFR 分级 / 固定 8 章 / 每词跨 ≥7 章），"
         "**%d 部旧规则样例**（无任务包，保留原稿，按出现次数校验）。"
         % (new_total, len(old_list)))
L.append("")
L.append("> 扩容口径：80 本 ≥1500 词词书 × 5 题材（修仙/穿越/都市/末世/重生）= **400 部**；"
         "其中 54 部由原有作品复用、346 部为新增。另有 67 部（26 部题材不符 + 41 部小词书）"
         "额外保留，故中文线总计 %d 部。" % len(NOVELS))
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
print("MD 重写完成：%d 部 / 新规则稿 %d / 旧样例 %d" % (len(NOVELS), new_total, len(old_list)))
