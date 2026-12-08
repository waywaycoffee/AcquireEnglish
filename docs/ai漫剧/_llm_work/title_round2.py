#!/usr/bin/env python3
"""第二轮：给没过门槛的书补候选（带禁用名单 + 更高温度），再打分，最后做全库去重选优。

python3 title_round2.py --genre 修仙
"""
import argparse, csv, json, os, re, sys, threading, urllib.request
from concurrent.futures import ThreadPoolExecutor

BASE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(BASE, "title_pipe")
sys.path.insert(0, BASE)
from title_score import load_cfg, call_judge, DIMS  # noqa
from title_pipeline import digest, score_one  # noqa

GEN2 = """你是中文出版编辑。这本书已经起过一轮书名，编辑不满意，理由是：太泛、换到同题材别的书上也能用、读不出这本书独有的东西。

请重起 10 个，要求：
1. 先从正文节选里挑出 6 个「只有这本书有」的具体物件或动作（原文里真实出现过的），列在 anchors 里，每个附原文 3–8 字。
2. 书名必须从这些 anchors 里长出来，2–5 字，不许带标点。
3. 禁止：编号腔（第X夜/第X层/第X日）、虚词套语（之前/之后/那一年/之外/之上/之下/重来/错位/未眠/不熄/长明/有光/不语/初开）。
4. 禁止下面这批已经用过、太泛的词：{BAN}
5. 10 个之间句式不同，至少 3 个能让人立刻问出一句具体的话。
6. 宁可不美，不可不具体。

只输出 JSON：{"anchors":[{"a":"物件","q":"原文"}],"titles":[{"t":"书名","why":"一句话"}]}"""


def gen2(stem, genre, ban, key, url, model):
    d = digest(stem)
    if not d:
        return stem, None
    prompt = GEN2.replace("{BAN}", "、".join(ban))
    body = json.dumps({"model": model,
                       "messages": [{"role": "user", "content": prompt + "\n\n题材：%s\n\n%s" % (genre, d)}],
                       "temperature": 1.0, "max_tokens": 1800}).encode()
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer " + key})
    for a in range(3):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                txt = json.loads(r.read().decode())["choices"][0]["message"]["content"]
            obj = json.loads(re.search(r"\{[\s\S]*\}", txt).group(0))
            bad = re.compile(r"第[一二三四五六七八九十百千\d]+(夜|层|日|座|年|天|次|回|章)|之前|之后|那一年|最后一页|之外|之上|之下|重来|错位|未眠|不熄|长明|有光|不语|初开")
            ok, seen = [], set()
            for it in obj.get("titles", []):
                t = str(it.get("t", "")).strip().strip("《》")
                if 2 <= len(t) <= 5 and not bad.search(t) and t not in seen and t not in ban:
                    seen.add(t); ok.append({"t": t, "why": it.get("why", "")})
            obj["titles"] = ok
            return stem, obj
        except Exception as e:
            if a == 2:
                return stem, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--min-avg", type=float, default=3.6)
    ap.add_argument("--only-score", action="store_true")
    args = ap.parse_args()
    key, url, model = load_cfg()
    g = args.genre
    cand = json.load(open(os.path.join(OUT, "cand_%s.json" % g), encoding="utf-8"))
    sc = json.load(open(os.path.join(OUT, "score_%s.json" % g), encoding="utf-8"))

    def passed(rows):
        return any(r.get("pass") for r in rows) if rows else False

    fails = [k for k, v in sc.items() if not passed(v)]
    print("待补：%d" % len(fails))
    # 禁用名单：全库已出现的候选词
    from collections import Counter
    cnt = Counter(r["title"] for v in sc.values() for r in v if r.get("title"))
    ban = [t for t, c in cnt.most_common(40)]
    print("禁用高频：", "、".join(ban[:15]))

    r2 = {}
    p2 = os.path.join(OUT, "cand2_%s.json" % g)
    if args.only_score and os.path.exists(p2):
        r2 = json.load(open(p2, encoding="utf-8"))
        print("复用 cand2：%d" % len(r2))
    lock = threading.Lock()
    def job(k):
        genre = k.split("_")[1]
        s, o = gen2(k, genre, ban, key, url, model)
        with lock:
            r2[s] = o
    if not r2:
        with ThreadPoolExecutor(args.workers) as ex:
            list(ex.map(job, fails))
        json.dump(r2, open(p2, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    spines = [(k, v["story_spine"]) for k, v in cand.items() if v.get("story_spine")]
    order = {k: i for i, (k, _) in enumerate(spines)}
    def job2(k):
        o = r2.get(k)
        if not o or not o.get("titles"):
            return k, None
        o.setdefault("story_spine", (cand.get(k) or {}).get("story_spine", ""))
        idx = order.get(k, 0)
        fs = spines[(idx + 13) % len(spines)][1]
        return score_one(k, o, fs, k.split("_")[1], key, url, model)
    res2 = {}
    def wrap(k):
        kk, rows = job2(k)
        with lock:
            res2[kk] = rows
    with ThreadPoolExecutor(args.workers) as ex:
        list(ex.map(wrap, fails))

    # 合并：取两轮中过门槛的最高分
    final = {}
    for k in cand:
        a = sc.get(k) or []
        b = res2.get(k) or []
        pool = [r for r in a if "error" not in r] + [r for r in b if "error" not in r]
        pool.sort(key=lambda x: (-x["pass"], -x["sort"]))
        final[k] = pool
    json.dump(final, open(os.path.join(OUT, "final_%s.json" % g), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # 全库去重：同一书名被多本选为第一时，只留给分高的
    first = {}
    for k, rows in final.items():
        if rows:
            first.setdefault(rows[0]["title"], []).append(k)
    clash = {t: ks for t, ks in first.items() if len(ks) > 1}

    csvp = os.path.join(OUT, "短名单_%s.csv" % g)
    nok = 0
    with open(csvp, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["序号", "旧书名", "故事内核", "候选1", "分", "Δ", "候选2", "分", "Δ", "候选3", "分", "Δ", "过门槛", "撞名"])
        for k in sorted(final, key=lambda x: int(x.split("_")[0])):
            rows = final[k][:3]
            sp = (cand.get(k) or {}).get("story_spine", "")
            cells = []
            for r in rows:
                cells += [r["title"], r["avg"], r["delta"]]
            while len(cells) < 9:
                cells.append("")
            ok = bool(rows and rows[0]["pass"])
            nok += ok
            w.writerow([k.split("_")[0], "_".join(k.split("_")[2:]), sp] + cells
                       + ["是" if ok else "否", "是" if rows and rows[0]["title"] in clash else ""])
    print("过门槛：%d/%d  撞名组：%d" % (nok, len(final), len(clash)))
    print("CSV →", csvp)


if __name__ == "__main__":
    sys.exit(main())
