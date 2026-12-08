#!/usr/bin/env python3
"""根治第二步：把差异词里的人物名剔掉，只留「物件/动作/数字」。

判据：一个 2–3 字词，如果它后面 40% 以上接的是 说/道/问/笑/点头/抬/看/想 等，
那它是人名，不是物象。
"""
import argparse, json, os, re, sys, collections

BASE = os.path.dirname(os.path.abspath(__file__))
BOOKS = os.path.join(os.path.dirname(BASE), "books")
VERBS = "说道问笑点头抬看想问该答走站坐拿放低摇摆转身皱眉哼愣眨"


def is_person(w, text):
    occ = [m.start() for m in re.finditer(re.escape(w), text)]
    if not occ:
        return False
    nxt = sum(1 for i in occ if i + len(w) < len(text) and text[i + len(w)] in VERBS)
    # 也看前面是不是「叫」「是」「老」等称呼标记
    prv = sum(1 for i in occ if i > 0 and text[i - 1] in "叫是老小阿")
    return (nxt + prv) / len(occ) >= 0.4


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    args = ap.parse_args()
    p = os.path.join(BASE, "title_pipe", "anchors_%s.json" % args.genre)
    anchors = json.load(open(p, encoding="utf-8"))
    out = {}
    for stem, arr in anchors.items():
        text = open(os.path.join(BOOKS, stem + ".md"), encoding="utf-8").read()
        keep = []
        for a in arr:
            if is_person(a["w"], text):
                continue
            keep.append(a)
        out[stem] = keep[:16]
    q = os.path.join(BASE, "title_pipe", "objects_%s.json" % args.genre)
    json.dump(out, open(q, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("→", q)
    for stem in list(out)[:6]:
        print(stem, "→", "、".join("%s(%d)" % (x["w"], x["n"]) for x in out[stem][:8]))


if __name__ == "__main__":
    sys.exit(main())
