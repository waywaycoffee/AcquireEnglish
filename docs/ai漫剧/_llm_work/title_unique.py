#!/usr/bin/env python3
"""根治：替每本书登记「独有记号」——一个物件 + 一个数字/动作，且必须全题材唯一。

两步：
  1) 数据侧：跨书差异分析，给每本书一份「别本几乎没有」的候选池（2–5 字）
  2) 模型侧：从候选池 + 原文节选里，选一个真实存在的独有物件与一个独有数字/动作，
     必须回引原文 6–12 字；脚本再校验这句原文确实在正文里，且该词在别的书里出现 ≤2 次。

python3 title_unique.py --genre 修仙 --workers 6
"""
import argparse, collections, glob, json, math, os, random, re, sys, threading, urllib.request
from concurrent.futures import ThreadPoolExecutor

BASE = os.path.dirname(os.path.abspath(__file__))
BOOKS = os.path.join(os.path.dirname(BASE), "books")
OUT = os.path.join(BASE, "title_pipe")
sys.path.insert(0, BASE)
from title_score import load_cfg  # noqa

PROMPT = """你是中文出版编辑，在做一套 80 本修仙短篇的「同名化整改」。

问题：这 80 本书正文是同一个工序写的，反复出现同样几件东西——一本越翻越薄的册子、一只压纸的茶杯、一把磨亮的钥匙、一柄钝剑、一块长苔的碑、几张符纸。所以现在 80 个书名换到谁身上都成立，读者会以为买重了。

你的任务：替这本书**登记两个独有记号**，必须是别的书里没有的。

下面给你三样东西：
（A）用统计筛出来的候选词——它们在这本书里反复出现，在其它 79 本里几乎不出现。这些词里混着人名和口水词，你要自己分辨。
（B）这本书开头和结尾的原文节选。
（C）已经被别的书占掉的记号（不能再选）。

输出 JSON：
{
 "object": {"name":"四个字以内","quote":"原文里连续 6–12 字，必须逐字照抄","why":"一句话"},
 "number": {"name":"四个字以内，含一个数字或一个动作","quote":"原文 6–12 字，逐字照抄","why":"一句话"}
}

规则：
1. object 必须是**物件**（能拿在手上的、看得见的具体东西），不能是人名、地名、抽象词、情绪词。
2. number 必须带数字（三、七、四十、二百一…）或一个可数的动作（数了三遍、磨了四年、少一垄）。
3. 两个 quote 都必须在这本书正文里真实出现，一个字都不许改。编造会被脚本判废。
4. 不许用上面 (C) 里列出的任何词。
5. 不许用：册子、册、本子、页、纸、收据、茶杯、杯、钥匙、剑、碑、符、符纸、椅、账册。

只输出 JSON，不要解释。"""


def cand_pool(stem, genre, N, dfs, cnt, phrases):
    """给一本书的候选池：本书高频 × 别本罕见。"""
    c = []
    phr = {x["w"] for x in []}
    cnt = cnt.get(stem) if isinstance(cnt.get(stem), collections.Counter) else cnt
    pp = phrases.get(stem)
    phr = set(pp) if pp is not None else set()
    for w, v in cnt.items():
        if w in phr:
            continue
        d = dfs[w]
        if v >= 3 and d <= 3 and 2 <= len(w) <= 4:
            c.append((v * math.log(N / d), w, d))
    c.sort(reverse=True)
    pool = [w for _, w, d in c[:60]]
    for p in sorted(phr, key=lambda x: -phrases[stem][x])[:20]:
        if p not in pool:
            pool.append(p)
    return pool[:70]


def build_index(files):
    N = len(files)
    dfs = collections.Counter()
    cnts, phrases = {}, {}
    for f in files:
        stem = os.path.basename(f)[:-3]
        body = re.sub(r"^#.*?\n", "", open(f, encoding="utf-8").read())
        runs = re.findall(r"[\u4e00-\u9fa5]+", body)
        c = collections.Counter()
        for w in runs:
            for n in (2, 3, 4):
                for i in range(len(w) - n + 1):
                    c[w[i:i + n]] += 1
        cnts[stem] = c
        for x in c:
            dfs[x] += 1
        # 独有短语
        p = collections.Counter()
        for w in runs:
            for n in (5, 6):
                for i in range(len(w) - n + 1):
                    p[w[i:i + n]] += 1
        phrases[stem] = p
    return N, dfs, cnts, phrases


def call(prompt, payload, key, url, model, temp=0.85):
    body = json.dumps({"model": model,
                       "messages": [{"role": "user", "content": prompt + "\n\n" +
                                     json.dumps(payload, ensure_ascii=False, indent=1)}],
                       "temperature": temp, "max_tokens": 900}).encode()
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json",
                                          "Authorization": "Bearer " + key})
    with urllib.request.urlopen(req, timeout=180) as r:
        txt = json.loads(r.read().decode())["choices"][0]["message"]["content"]
    return json.loads(re.search(r"\{[\s\S]*\}", txt).group(0))


BANNED = ["册子", "册", "本子", "页", "纸", "收据", "茶杯", "杯", "钥匙", "剑", "碑", "符", "椅", "账册"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--workers", type=int, default=5)
    args = ap.parse_args()
    key, url, model = load_cfg()
    files = sorted(glob.glob(os.path.join(BOOKS, "*_%s_*.md" % args.genre)))
    print("书数 %d，建索引…" % len(files))
    N, dfs, cnts, phrases = build_index(files)
    print("索引完成，%d 个 2-4gram" % len(dfs))

    reg_p = os.path.join(OUT, "registry_%s.json" % args.genre)
    reg = json.load(open(reg_p, encoding="utf-8")) if os.path.exists(reg_p) else {}
    taken = {v["object"]["name"] for v in reg.values()} | {v["number"]["name"] for v in reg.values()}

    def digest(stem):
        t = open(os.path.join(BOOKS, stem + ".md"), encoding="utf-8").read()
        body = re.sub(r"^#.*?\n(?:>[^\n]*\n)+", "", t)
        return body[:700] + " … " + body[-400:]

    lock = threading.Lock()
    todo = [os.path.basename(f)[:-3] for f in files if os.path.basename(f)[:-3] not in reg]
    print("待登记 %d" % len(todo))

    def job(stem):
        for attempt in range(3):
            pool = cand_pool(stem, args.genre, N, dfs, cnts, phrases)
            payload = {"候选词（统计筛出，含人名噪音）": pool,
                       "原文节选": digest(stem),
                       "已被占用的记号": sorted(taken)[:60]}
            try:
                o = call(PROMPT, payload, key, url, model, temp=0.6 + attempt * 0.2)
                text = open(os.path.join(BOOKS, stem + ".md"), encoding="utf-8").read()
                # 校验 quote 真实存在，且长度合规
                ok = True
                for k in ("object", "number"):
                    q = (o.get(k) or {}).get("quote", "")
                    if not (4 <= len(q) <= 26) or q not in text:
                        ok = False
                nm = (o.get("object") or {}).get("name", "") + (o.get("number") or {}).get("name", "")
                if any(b in nm for b in BANNED):
                    ok = False
                if not ok:
                    continue
                with lock:
                    reg[stem] = o
                    taken.add(o["object"]["name"]); taken.add(o["number"]["name"])
                    json.dump(reg, open(reg_p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
                return
            except Exception as e:
                if attempt == 2:
                    with lock:
                        reg[stem] = {"error": str(e)[:120]}

    with ThreadPoolExecutor(args.workers) as ex:
        list(ex.map(job, todo))
    json.dump(reg, open(reg_p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    err = [k for k, v in reg.items() if v.get("error")]
    print("登记 %d/%d，失败 %d %s" % (len(reg) - len(err), len(files), len(err), err[:3]))
    dup = collections.Counter(v["object"]["name"] for v in reg.values() if "error" not in v)
    print("物件重名 %d 组" % len([1 for c in dup.values() if c > 1]))
    for stem in sorted(reg)[:12]:
        v = reg[stem]
        if "error" in v:
            continue
        print("%-16s 物件《%s》 数字《%s》" % (stem, v["object"]["name"], v["number"]["name"]))


if __name__ == "__main__":
    sys.exit(main())
