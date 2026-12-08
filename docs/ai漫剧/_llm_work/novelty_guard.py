#!/usr/bin/env python3
"""写作期防线：新稿提交前先过这道闸，拦住三个根上的病。

  python3 novelty_guard.py --draft ../_llm_work/agent_drafts/122_修仙_石阶之上.ch01.md --genre 修仙
  python3 novelty_guard.py --book 122_修仙_石阶之上            # 检查成稿
  python3 novelty_guard.py --rebuild                            # 重建指纹库（写新书前后都要）

三道闸：
  1. 复用句闸：与全库其它书逐句比对，命中即报（阈值 --dup 默认 1 本即算撞）
  2. 题材闸：题材禁用词表，修仙里出现手机/屏幕/老板 直接判废
  3. 独有记号闸：本书登记的记号必须出现 ≥3 次（--anchor 传入）
"""
import argparse, collections, glob, json, os, re, sys

BASE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(BASE)                     # docs/ai漫剧
BOOKS = os.path.join(ROOT, "books")
EN_BOOKS = os.path.join(ROOT, "english_books")
FP = os.path.join(BASE, "title_pipe", "sent_fp.json")

# 题材物质世界白名单的反面：这些词在对应题材里出现就判废
BAN = {
    "修仙": ["手机", "屏幕", "微信", "支付宝", "外卖", "地铁", "公交", "电脑", "键盘",
             "咖啡", "奶茶", "汉堡", "薯条", "牛仔裤", "西装", "领带", "手提箱",
             "相机", "激光", "唱片", "自行车", "汽车", "电梯", "超市", "便利店",
             "律师", "老板", "简历", "面试", "工资", "发票", "监控", "朋友圈", "直播"],
    "末世": ["修仙", "灵根", "丹药", "宗门"],
    "校园": [],
}

MARK = re.compile(r"【[^】]*】")


def sents(t, lo=12, hi=90):
    t = MARK.sub("", t)
    t = re.sub(r"^#.*?\n(?:>[^\n]*\n)+", "", t)      # 去掉首部元信息
    t = re.sub(r"^\s*\|.*$", "", t, flags=re.M)         # 去掉词表/表格行
    t = re.sub(r"^\s*[-|+]{3,}.*$", "", t, flags=re.M)
    t = re.sub(r"^\s*>[^\n]*$", "", t, flags=re.M)      # 引用行
    t = re.sub(r"^[^\n]*首现标注[^\n]*$", "", t, flags=re.M)
    return {s.strip() for s in re.split(r"[。！？\n]", t) if lo <= len(s.strip()) <= hi}


def rebuild():
    idx = collections.defaultdict(list)      # sentence -> [书stem]
    n = 0
    for d in (BOOKS, EN_BOOKS):
        for f in sorted(glob.glob(os.path.join(d, "*.md"))):
            stem = os.path.basename(f)[:-3]
            for s in sents(open(f, encoding="utf-8").read()):
                idx[s].append(stem)
            n += 1
    json.dump(idx, open(FP, "w", encoding="utf-8"), ensure_ascii=False)
    print("指纹库：%d 本书，%d 个不同句子 → %s" % (n, len(idx), FP))


def check(text, stem, genre, anchors=(), dup_allow=0):
    idx = json.load(open(FP, encoding="utf-8")) if os.path.exists(FP) else {}
    mine = sents(text)
    reused = []
    for s in mine:
        others = [x for x in idx.get(s, []) if x != stem]
        if len(others) > dup_allow:
            reused.append((s, others[:3], len(others)))
    reused.sort(key=lambda x: -x[2])

    bad_words = [(w, text.count(w)) for w in BAN.get(genre, []) if w in MARK.sub("", text)]
    miss = [a for a in anchors if a not in text]

    print("【复用句】%d 句撞车 / 本稿共 %d 句" % (len(reused), len(mine)))
    for s, o, c in reused[:8]:
        print("   ×%d  %s\n        也见于 %s" % (c, s[:40], "、".join(o)))
    print("【题材词】%s" % ("无" if not bad_words else "、".join("%s×%d" % x for x in bad_words)))
    print("【独有记号】%s" % ("未提供" if not anchors else
                          ("全部到位" if not miss else "缺 " + "、".join(miss))))
    ok = not reused and not bad_words and not miss
    print("\n判定：%s" % ("通过" if ok else "不通过"))
    return ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--draft")
    ap.add_argument("--book")
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--anchor", nargs="*", default=[])
    ap.add_argument("--dup", type=int, default=0)
    ap.add_argument("--rebuild", action="store_true")
    a = ap.parse_args()
    if a.rebuild:
        return rebuild()
    if a.book:
        p = os.path.join(BOOKS, a.book + ".md")
    else:
        p = a.draft
    if not p or not os.path.exists(p):
        print("找不到稿件：", p); return 1
    stem = os.path.basename(p)[:-3].split(".ch")[0]
    text = open(p, encoding="utf-8").read()
    return 0 if check(text, stem, a.genre, a.anchor, a.dup) else 2


if __name__ == "__main__":
    sys.exit(main())
