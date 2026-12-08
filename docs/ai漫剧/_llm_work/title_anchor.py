#!/usr/bin/env python3
"""根治第一步：跨书差异分析，替每本书挖出「只有它自己有的」词。

原理 = 替换测试的机器版：
  一个词在这本书里出现很多次、在同题材其他书里几乎不出现 → 它就是这本书独有的物象。
  score = 本书词频 × log(总书数 / 出现在几本书)
"""
import argparse, collections, glob, json, math, os, re, sys

BASE = os.path.dirname(os.path.abspath(__file__))
BOOKS = os.path.join(os.path.dirname(BASE), "books")

STOP = set("""的了着过是在有和就都不也很还只又再才更没这那他她它我你们自己
什么怎么为什么哪里因为所以但是如果但是然后已经还没一个一些这个那个这样那样
时候东西地方事情知道看见起来出来进去上下前后里外面手头眼睛嘴脸身子心里
一声一句一天一点一下一面一边一直一道一模一样""".split("\n"))
STOP = set(re.findall(r"[\u4e00-\u9fa5]+", " ".join(STOP)))


def chinese_runs(t):
    body = re.sub(r"^#.*?\n", "", t)
    return re.findall(r"[\u4e00-\u9fa5]+", body)


def grams(text, ns=(2, 3, 4)):
    c = collections.Counter()
    for w in chinese_runs(text):
        for n in ns:
            for i in range(len(w) - n + 1):
                g = w[i:i + n]
                c[g] += 1
    return c


def bad(g):
    if g[0] in "的了着过是在和就都也还又再才更没这那他她它我你":
        return True
    if g in STOP:
        return True
    # 全是功能词的组合
    if re.fullmatch(r"[的了着过是在有和就都不也很还只又再才更没]", g):
        return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--top", type=int, default=24)
    args = ap.parse_args()
    files = sorted(glob.glob(os.path.join(BOOKS, "*_%s_*.md" % args.genre)))
    print("书数 %d" % len(files))
    N = len(files)
    cnts, dfs = {}, collections.Counter()
    texts = {}
    for f in files:
        stem = os.path.basename(f)[:-3]
        t = open(f, encoding="utf-8").read()
        texts[stem] = t
        g = grams(t)
        cnts[stem] = g
        for x in g:
            dfs[x] += 1

    out = {}
    for stem, g in cnts.items():
        cand = []
        for w, c in g.items():
            if c < 3 or bad(w):
                continue
            d = dfs[w]
            if d > N * 0.25:          # 超过 1/4 的书里都有 → 不是独有
                continue
            sc = c * math.log(N / d)
            cand.append((sc, w, c, d))
        cand.sort(reverse=True)
        top = []
        seen = set()
        for sc, w, c, d in cand:
            # 去掉与已选词高度重叠的（同前缀）
            if any(w in x or x in w for x in seen):
                continue
            seen.add(w)
            top.append({"w": w, "n": c, "books": d, "score": round(sc, 1)})
            if len(top) >= args.top:
                break
        out[stem] = top

    p = os.path.join(BASE, "title_pipe", "anchors_%s.json" % args.genre)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    json.dump(out, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("→", p)
    # 看重复率：第一锚点里有多少被别的书也选走了
    firsts = collections.Counter(v[0]["w"] if v else "" for v in out.values())
    dup = [(w, c) for w, c in firsts.items() if c > 1]
    print("首锚重复 %d 组：%s" % (len(dup), dup[:8]))
    for stem in list(out)[:3]:
        print("\n", stem, "→", "、".join("%s(%d/%d本)" % (x["w"], x["n"], x["books"]) for x in out[stem][:10]))


if __name__ == "__main__":
    sys.exit(main())
