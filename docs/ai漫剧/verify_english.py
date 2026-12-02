#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-W2 纯英文小说全量校验（english_books/*.md）。

校验项：
1. 每部 META 块六项齐全（wordbook/theme/new_word_list/review_word_list/
   proper_noun_list/hard_word_with_cn）。
2. 每个新词全书出现 >= 7（MIN_REPEAT）。
3. 每个新词在引入章出现 >= 2（T-W2 复现规则 六.1）。
4. 词汇来源：正文 token 只来自 BASE ∪ 目标词 ∪ 专有名词 ∪ 主题难词；
   主题难词必须在正文首现处带 (中文) 注释，并登记在 hard_word_with_cn。
5. 目标词全部真实存在于对应词书 JSON。
6. 章数 = 6，章标题 Chapter N。
"""

import glob
import json
import os
import re
import sys
from collections import Counter, defaultdict

import importlib.util

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("ge", os.path.join(HERE, "generate_english.py"))
ge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ge)

OUT = os.path.join(HERE, "english_books")
META_RE = re.compile(r"<!--META-->\n(.*?)<!--END_META-->", re.DOTALL)
CH_RE = re.compile(r"\n## Chapter (\d+) (.+?)\n")
TABLE_RE = re.compile(r"^\| ([a-z]+) \| [^|]* \| 第(\d+)章 \| (\d+) \|$", re.M)


def main():
    files = sorted(glob.glob(os.path.join(OUT, "*.md")))
    errors = []
    books_cache = {}

    def book_words(bid):
        if bid not in books_cache:
            for p in glob.glob(os.path.join(ge.SYL, "*.json")):
                try:
                    d = json.load(open(p, encoding="utf-8"))
                except Exception:
                    continue
                if isinstance(d, dict) and str(d.get("id")) == bid:
                    books_cache[bid] = {str(w.get("word") or "").strip().lower()
                                        for w in (d.get("words") or []) if isinstance(w, dict)}
                    break
            else:
                books_cache[bid] = set()
        return books_cache[bid]

    for f in files:
        raw = open(f, encoding="utf-8").read()
        base = os.path.basename(f)
        m = META_RE.search(raw)
        if not m:
            errors.append("%s: missing META" % base)
            continue
        meta = {}
        for line in m.group(1).splitlines():
            if ":" in line:
                k, v = line.split(":", 1)
                meta[k.strip()] = v.strip()

        for key in ("wordbook", "theme", "new_word_list", "review_word_list",
                    "proper_noun_list", "hard_word_with_cn"):
            if key not in meta:
                errors.append("%s: META missing %s" % (base, key))

        new_words = [x for x in meta.get("new_word_list", "[]").strip("[]").split(",") if x]
        hard = [x for x in meta.get("hard_word_with_cn", "[]").strip("[]").split(",") if x]
        names = [x for x in meta.get("proper_noun_list", "[]").strip("[]").split(",") if x]

        raw_body = raw.split("<!--END_META-->")[1].split("\n---\n")[0]
        body_all = "\n".join(ln for ln in raw_body.splitlines()
                             if not ln.startswith("## Chapter"))
        chapters = CH_RE.findall(raw_body)
        if len(chapters) != 6:
            errors.append("%s: chapters=%d != 6" % (base, len(chapters)))

        # 全书出现次数
        low = body_all.lower()
        occ = {w: ge.count_word(low, w) for w in new_words}
        for w, c in occ.items():
            if c < 7:
                errors.append("%s: %s occurs %d < 7" % (base, w, c))

        # 引入章 >=2（用词表首现章）
        table = TABLE_RE.findall(raw)
        for w, first, cnt in table:
            if w not in occ:
                errors.append("%s: table word %s not in META" % (base, w))
                continue
            chs = CH_RE.split(raw_body)
            # chs: [pre, num1, title1, body1, num2, title2, body2, ...] -> 第k章正文在 3k
            idx = int(first)
            ch_body = chs[idx * 3] if len(chs) > idx * 3 else ""
            c_in_intro = ge.count_word(ch_body.lower(), w)
            if c_in_intro < 2:
                errors.append("%s: %s intro ch%d has %d < 2" % (base, w, idx, c_in_intro))
            if int(cnt) < 7:
                errors.append("%s: %s table count %d < 7" % (base, w, int(cnt)))

        # 词汇来源校验
        lex_zh = {}
        theme = next((t for t in ge.THEMES if t["tw2"] == meta.get("theme")), None)
        if theme:
            lex_zh = theme["lex"]
        allowed = set(ge.BASE) | set(new_words) | set(lex_zh)
        for n in names:
            allowed |= {t.lower() for t in n.split()}
        allowed |= {"mr", "mrs"}
        bad = ge.check_body(body_all, set(new_words), allowed)
        if bad:
            errors.append("%s: foreign tokens %s" % (base, sorted(bad.items(), key=lambda x: -x[1])[:5]))

        # 难词注释校验
        for h in hard:
            if h not in lex_zh:
                errors.append("%s: hard word %s not in theme lex" % (base, h))
            elif not re.search(r"%s \(%s\)" % (re.escape(h), lex_zh[h]), body_all):
                errors.append("%s: hard word %s missing inline gloss" % (base, h))
        used_lex = [h for h in lex_zh if re.search(r"(?<![a-zA-Z])%s(?![a-zA-Z])" % h, low)]
        for h in used_lex:
            if h not in hard:
                errors.append("%s: lex word %s used but not in hard_word_with_cn" % (base, h))

        # 目标词存在于词书
        bid_match = re.match(r"(\d+)_", base)
        wb_words = set()
        if theme:
            idx_data = json.load(open(os.path.join(HERE, "english_books_index.json"), encoding="utf-8"))
            for n in idx_data["novels"]:
                if n["file"] == base:
                    wb_words = book_words(n["book_id"])
                    break
        if wb_words:
            for w in new_words:
                if w not in wb_words:
                    errors.append("%s: %s not in wordbook" % (base, w))

    print("files: %d" % len(files))
    print("errors: %d" % len(errors))
    for e in errors[:20]:
        print(" -", e)
    if not errors:
        print("ALL PASS")


if __name__ == "__main__":
    main()
