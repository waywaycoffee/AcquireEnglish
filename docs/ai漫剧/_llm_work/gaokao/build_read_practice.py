#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把《囤货的人》30 章正文转成"三遍读"网页（读→忆→写）。
用法：python3 build_read_practice.py
输出：三遍读/囤货的人_三遍读.html
"""
import json, os, re, glob

BASE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(BASE, "三遍读")
ANN = re.compile(r"【([A-Za-z][A-Za-z']*) ([^】]+)】")

def parse_chapter(path):
    raw = open(path, encoding="utf-8").read()
    lines = [l.strip() for l in raw.split("\n")]
    title = lines[0].lstrip("# ").strip()
    body = [l for l in lines[1:] if l]
    paras = []
    for p in body:
        segs, pos = [], 0
        for m in ANN.finditer(p):
            if m.start() > pos:
                segs.append({"t": p[pos:m.start()]})
            segs.append({"w": m.group(1), "g": m.group(2)})
            pos = m.end()
        if pos < len(p):
            segs.append({"t": p[pos:]})
        paras.append(segs)
    return title, paras

def main():
    import sys
    genre = sys.argv[1] if len(sys.argv) > 1 else "末世"
    book  = sys.argv[2] if len(sys.argv) > 2 else "囤货的人"
    chapters = []
    for n in range(1, 31):
        f = os.path.join(BASE, "drafts", "%s.ch%02d.md" % (genre, n))
        title, paras = parse_chapter(f)
        words = [s["w"] for p in paras for s in p if "w" in s]
        chapters.append({"n": n, "title": title, "paras": paras, "words": words})
    data = json.dumps(chapters, ensure_ascii=False)
    tpl = open(os.path.join(BASE, "三遍读_tpl.html"), encoding="utf-8").read().replace("__BOOK__", book)
    os.makedirs(OUT_DIR, exist_ok=True)
    out = os.path.join(OUT_DIR, "%s_三遍读.html" % book)
    open(out, "w", encoding="utf-8").write(tpl.replace("__DATA__", data))
    total = sum(len(c["words"]) for c in chapters)
    print("章节 %d，标注 %d，输出 %s" % (len(chapters), total, out))

if __name__ == "__main__":
    main()
