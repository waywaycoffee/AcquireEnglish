#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""校验 books/ 下全部漫剧（新规则版）。

- 每词跨 >=7 个不同章出现（同章多次只算 1）——适用于「每词跨 ≥7 章出现」标记的新稿
- 旧稿（按出现次数）：每词全书出现 >=7 次
- 每章不同词数 <= 词书 CEFR 上限（仅校验新稿）
- 标注格式：首现【word 中文】、复现 word【中文】
- 词汇来源：词表词必须在该书挂载词书里
"""
import json
import os
import re
import glob
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SYL = os.path.join(ROOT, "services/api/data/syllabus")
sys.path.insert(0, HERE)
from cefr import level_of, per_chapter_cap  # noqa: E402

BAD_EMPTY = re.compile(r"【\s*】")
BAD_DOUBLE = re.compile(r"】\s*【")

CH_SPLIT = re.compile(r"^## \d+章(?:[ \t]+.*)?$", re.M)
ROW = re.compile(r"^\| ([a-z][a-z' -]*) \| ([^|]*) \| 第(\d+)章 \| (\d+) \|$", re.M)


def main():
    skip_pending = "--skip-pending" in sys.argv
    pending = 0
    idx = json.load(open(os.path.join(HERE, "books_index.json"), encoding="utf-8"))
    by_id = {}
    for p in glob.glob(os.path.join(SYL, "*.json")):
        n = os.path.basename(p)
        if n.startswith("."):
            continue
        try:
            d = json.load(open(p, encoding="utf-8"))
        except Exception:
            continue
        if isinstance(d, dict):
            by_id[str(d.get("id") or os.path.splitext(n)[0])] = {
                str(x.get("word") or "").strip().lower() for x in d.get("words") or [] if isinstance(x, dict)
            }

    # 任务包词池兜底：部分书挂载的 wordbook JSON 未随仓库提供（悬空 book_id），
    # 此时用词书的权威来源 = 任务包 all_words，避免误报「不在词书」。
    task_pool = {}
    for tp in glob.glob(os.path.join(HERE, "_llm_work", "agent_tasks", "*.json")):
        try:
            td = json.load(open(tp, encoding="utf-8"))
            ws = td.get("all_words") or []
            if ws:
                task_pool[os.path.splitext(os.path.basename(tp))[0]] = {
                    str(w.get("word") or "").strip().lower() for w in ws
                    if isinstance(w, dict)
                }
        except Exception:
            pass

    errs = []
    total_ch = 0
    for nov in idx["novels"]:
        path = os.path.join(HERE, "books", nov["file"])
        if not os.path.exists(path):
            if skip_pending:
                pending += 1
                continue
            errs.append((nov["file"], "文件缺失"))
            continue
        text = open(path, encoding="utf-8").read()
        marker = "### 词表"
        body = text.split(marker)[0]
        total_ch += len(body)
        pool = by_id.get(nov["book_id"], set())
        if not pool:
            stem = os.path.splitext(nov["file"])[0]
            pool = task_pool.get(stem, set())

        if BAD_EMPTY.search(body):
            errs.append((nov["file"], "空标注"))
        if BAD_DOUBLE.search(body):
            errs.append((nov["file"], "标注叠加"))

        rows = ROW.findall(text)
        expect = nov.get("core_words", len(rows))
        if len(rows) != expect:
            errs.append((nov["file"], "词表行数不符 %d/%d" % (len(rows), expect)))

        is_new = "每词跨 ≥" in text
        ch_bodies = CH_SPLIT.split(body)[1:] if "## " in body else []
        if is_new and ch_bodies:
            book_path = os.path.join(SYL, nov["book_id"] + ".json")
            if os.path.exists(book_path):
                lvl = level_of(json.load(open(book_path, encoding="utf-8")))
                cap = per_chapter_cap(lvl)
                core = {w for w, *_ in rows}
                for ci, cb in enumerate(ch_bodies, 1):
                    n_diff = len({w for w in core
                                  if re.search(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), cb.lower())})
                    if n_diff > cap:
                        errs.append((nov["file"], "第%d章 %d 词超 %s 上限 %d" % (ci, n_diff, lvl, cap)))

        for w, zh, first, cnt in rows:
            if is_new and ch_bodies:
                actual = sum(1 for cb in ch_bodies
                             if re.search(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), cb.lower()))
                if actual < 7:
                    errs.append((nov["file"], "%s 仅跨 %d 章" % (w, actual)))
            else:
                total = len(re.findall(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), body.lower()))
                if total < 7:
                    errs.append((nov["file"], "%s 仅出现 %d 次" % (w, total)))
            if w not in pool:
                errs.append((nov["file"], "%s 不在词书" % w))
            fm = re.search(r"【%s\s+%s】" % (re.escape(w), re.escape(zh)), body)
            if not fm:
                errs.append((nov["file"], "%s 缺少首次完整标注" % w))

        for m in re.finditer(r"【([^】]+)】", body):
            inner = m.group(1).strip()
            ok_first = re.match(r"^[a-zA-Z][a-zA-Z' -]{1,68}\s+[\u4e00-\u9fff、，]{1,14}$", inner)
            ok_short = re.match(r"^[\u4e00-\u9fff、，]{1,14}$", inner)
            if not (ok_first or ok_short):
                errs.append((nov["file"], "标注格式异常: 【%s】" % inner[:24]))

    print("books:", len(idx["novels"]) - pending)
    if pending:
        print("pending(尚未产出):", pending)
    print("body chars:", total_ch, "avg:", total_ch // max(1, len(idx["novels"]) - pending))
    print("errors:", len(errs))
    for e in errs[:40]:
        print("  ", e)
    if len(errs) > 40:
        print("   ... 其余 %d 条省略" % (len(errs) - 40))
    if not errs:
        print("ALL PASS" if not pending else "ALL PASS（已产出部分；%d 部待生成）" % pending)


if __name__ == "__main__":
    main()
