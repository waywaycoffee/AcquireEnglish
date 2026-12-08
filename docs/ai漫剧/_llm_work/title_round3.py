#!/usr/bin/env python3
"""第三轮：只救被判为「撞道具/撞句式/不过门槛」的书。

禁用整套道具词与「谁X」句式，逼模型从正文里找动作、数字、称呼、对白。
python3 title_round3.py --genre 修仙
"""
import argparse, json, os, re, sys, threading, urllib.request, collections
from concurrent.futures import ThreadPoolExecutor

BASE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(BASE, "title_pipe")
sys.path.insert(0, BASE)
from title_score import load_cfg  # noqa
from title_pipeline import digest, score_one  # noqa

BAN_PROP = "册、册子、账册、本子、页、书页、纸、收据、茶杯、杯、钥匙、剑、碑、符、符纸、椅、椅背"
PROPS = ["册", "本子", "页", "纸", "收据", "杯", "钥匙", "剑", "碑", "符", "椅", "账", "字", "墨", "柜", "门"]

GEN3 = """你是中文出版编辑。同一套书里已经有 79 本起了名，编辑发现所有书名都在写同样的几件东西：一本越翻越薄的册子、一只压纸的茶杯、一把磨亮的钥匙、一柄钝剑、一块长苔的碑。这不行——读者买第 5 本时会以为买重了。

现在轮到这本书。要求：

1. 先说清：这 79 本都在写「册子/杯/钥匙/剑/碑/符」这套道具，所以这本书**一件都不许用**（{BAN}）。
2. 从下面正文节选里找 5 个**别人没用过**的具体东西：可以是一个动作（谁做了什么，做了几次）、一个数字、一个称呼（别人怎么叫他）、一句对白（原话）、一个身体感受。列进 anchors，每个附原文 3–8 字。
3. 从 anchors 里长出 8 个书名：2–5 字，不许带标点，不许出现上面那些道具词，不许出现「谁……」「第X……」句式，不许出现 之前/之后/之外/之上/之下/重来/错位/未眠/不熄/长明/有光/不语/初开。
4. 8 个书名里，至少 3 个必须**带一个数字或一个动作**（不是状态形容词）。
5. 读者看到要能问出一句具体的话：他怎么了？为什么是那个数？谁让他做这件事？

只输出 JSON：{"anchors":[{"a":"…","q":"原文"}],"titles":[{"t":"…","why":"…"}]}"""


def gen3(stem, key, url, model):
    d = digest(stem)
    if not d:
        return stem, None
    prompt = GEN3.replace("{BAN}", BAN_PROP)
    body = json.dumps({"model": model,
                       "messages": [{"role": "user", "content": prompt + "\n\n题材：修仙\n\n" + d}],
                       "temperature": 1.0, "max_tokens": 1600}).encode()
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer " + key})
    for a in range(3):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                txt = json.loads(r.read().decode())["choices"][0]["message"]["content"]
            obj = json.loads(re.search(r"\{[\s\S]*\}", txt).group(0))
            ok, seen = [], set()
            for it in obj.get("titles", []):
                t = str(it.get("t", "")).strip().strip("《》")
                if not (2 <= len(t) <= 5) or t in seen:
                    continue
                if any(p in t for p in PROPS):
                    continue
                if re.search(r"^(谁|第)|之前|之后|之外|之上|之下|重来|错位|未眠|不熄|长明|有光|不语|初开", t):
                    continue
                seen.add(t)
                ok.append({"t": t, "why": it.get("why", "")})
            obj["titles"] = ok
            return stem, obj
        except Exception:
            if a == 2:
                return stem, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--workers", type=int, default=6)
    args = ap.parse_args()
    g = args.genre
    key, url, model = load_cfg()
    cand = json.load(open(os.path.join(OUT, "cand_%s.json" % g), encoding="utf-8"))
    ch = json.load(open(os.path.join(OUT, "定稿_%s.json" % g), encoding="utf-8"))

    # 找出要救的：未过门槛 / 撞道具 / 撞句式
    pc = collections.Counter()
    def prop(t):
        for p in PROPS:
            if p in t:
                return p
        return "其它"
    for k, r in ch.items():
        pc[prop(r["title"])] += 1
    fix = []
    for k, r in ch.items():
        p = prop(r["title"])
        if (not r["pass"]) or pc[p] >= 3 or r["title"].startswith("谁"):
            fix.append(k)
    print("待救：%d" % len(fix))

    p3 = os.path.join(OUT, "cand3_%s.json" % g)
    r3 = json.load(open(p3, encoding="utf-8")) if os.path.exists(p3) else {}
    lock = threading.Lock()
    todo = [k for k in fix if k not in r3]
    def job(k):
        s, o = gen3(k, key, url, model)
        with lock:
            r3[s] = o
    if todo:
        with ThreadPoolExecutor(args.workers) as ex:
            list(ex.map(job, todo))
        json.dump(r3, open(p3, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    spines = [(k, v["story_spine"]) for k, v in cand.items() if v.get("story_spine")]
    order = {k: i for i, (k, _) in enumerate(spines)}
    res = {}
    def job2(k):
        o = r3.get(k)
        if not o or not o.get("titles"):
            return k, []
        o["story_spine"] = cand[k]["story_spine"]
        fs = spines[(order.get(k, 0) + 17) % len(spines)][1]
        return score_one(k, o, fs, g, key, url, model)
    with ThreadPoolExecutor(args.workers) as ex:
        for k, rows in ex.map(job2, fix):
            res[k] = [r for r in rows if "error" not in r]
    json.dump(res, open(os.path.join(OUT, "score3_%s.json" % g), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # 合并：救过的书，新候选优先（分数不低于原分 - 0.4 就换）
    used = {r["title"] for k, r in ch.items() if k not in fix}
    final = {}
    for k, r in ch.items():
        final[k] = r
    for k in fix:
        best = None
        for r in sorted(res.get(k, []), key=lambda x: -x["sort"]):
            if r["title"] in used:
                continue
            if r["avg"] >= (ch[k]["avg"] - 0.4) and r["pass"]:
                best = r
                break
        if not best:
            for r in sorted(res.get(k, []), key=lambda x: -x["sort"]):
                if r["title"] not in used and r["avg"] >= ch[k]["avg"]:
                    best = r
                    break
        if best:
            used.discard(ch[k]["title"])
            used.add(best["title"])
            final[k] = best
    json.dump(final, open(os.path.join(OUT, "定稿_%s.json" % g), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    pc2 = collections.Counter()
    for r in final.values():
        pc2[prop(r["title"])] += 1
    print("换掉：%d  过门槛：%d/%d" % (sum(1 for k in fix if final[k] is not ch[k]),
                                   sum(1 for r in final.values() if r["pass"]), len(final)))
    print("物件分布", pc2.most_common(10))
    for k in sorted(final, key=lambda x: int(x.split("_")[0])):
        r = final[k]
        print("%-3s %-6s %-8s %.1f Δ%d %s" % (k.split("_")[0], "_".join(k.split("_")[2:]),
                                             r["title"], r["avg"], r["delta"], "" if r["pass"] else "△"))


if __name__ == "__main__":
    sys.exit(main())
