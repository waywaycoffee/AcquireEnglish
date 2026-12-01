#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""校验 books/ 下全部漫剧：出现次数、标注格式、词汇来源。"""

import json
import os
import re
import glob

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SYL = os.path.join(ROOT, "services/api/data/syllabus")

BAD_EMPTY = re.compile(r"【\s*】")
BAD_DOUBLE = re.compile(r"】\s*【")
FIRST_MARK = re.compile(r"【([a-z][a-z' -]*?)\s+([^】]{1,12})】")
SHORT_MARK = re.compile(r"(?<![a-zA-Z])([a-z][a-z' -]*?)【([^】]{1,12})】")


def main():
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

    errs = []
    total_ch = 0
    for nov in idx["novels"]:
        path = os.path.join(HERE, "books", nov["file"])
        text = open(path, encoding="utf-8").read()
        body = text.split("---\n\n### 词表")[0]
        total_ch += len(body)
        pool = by_id.get(nov["book_id"], set())

        if BAD_EMPTY.search(body):
            errs.append((nov["file"], "空标注"))
        if BAD_DOUBLE.search(body):
            errs.append((nov["file"], "标注叠加"))

        # 词表行
        rows = re.findall(r"^\| ([a-z][a-z' -]*) \| ([^|]*) \| 第(\d+)章 \| (\d+) \|$", text, re.M)
        if len(rows) != nov["core_words"]:
            errs.append((nov["file"], "词表行数不符 %d/%d" % (len(rows), nov["core_words"])))
        for w, zh, first, cnt in rows:
            actual = len(re.findall(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % re.escape(w), body.lower()))
            if actual < 7:
                errs.append((nov["file"], "%s 仅出现 %d 次" % (w, actual)))
            if w not in pool:
                errs.append((nov["file"], "%s 不在词书" % w))
            # 首次标注格式
            fm = re.search(r"【%s\s+%s】" % (re.escape(w), re.escape(zh)), body)
            if not fm:
                errs.append((nov["file"], "%s 缺少首次完整标注" % w))
        # 括号内词形合法
        for m in re.finditer(r"【([^】]+)】", body):
            inner = m.group(1).strip()
            ok_first = re.match(r"^[a-zA-Z][a-zA-Z' -]{1,68}\s+[\u4e00-\u9fff、，]{1,14}$", inner)
            ok_short = re.match(r"^[\u4e00-\u9fff、，]{1,14}$", inner)
            if not (ok_first or ok_short):
                errs.append((nov["file"], "标注格式异常: 【%s】" % inner[:24]))

    print("books:", len(idx["novels"]))
    print("body chars:", total_ch, "avg:", total_ch // max(1, len(idx["novels"])))
    print("errors:", len(errs))
    for e in errs[:40]:
        print("  ", e)
    if not errs:
        print("ALL PASS")


if __name__ == "__main__":
    main()
