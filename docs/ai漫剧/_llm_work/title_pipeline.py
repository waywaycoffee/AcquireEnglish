#!/usr/bin/env python3
"""书名流水线：正文提料 → LLM 出候选 → 对抗配对打分 → 取前 3。

用法：
  python3 title_pipeline.py --genre 修仙              # 先出 spine+候选，再打分
  python3 title_pipeline.py --genre 修仙 --only-gen   # 只出候选
  python3 title_pipeline.py --genre 修仙 --only-score
  python3 title_pipeline.py --genre all --workers 8

产物：
  _llm_work/title_pipe/cand_<genre>.json     候选与 spine
  _llm_work/title_pipe/score_<genre>.json    对抗分
  _llm_work/title_pipe/短名单_<genre>.csv    前 3 供人挑
"""
import argparse, csv, json, os, re, sys, glob, threading
from concurrent.futures import ThreadPoolExecutor

BASE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(BASE, "title_pipe")
sys.path.insert(0, BASE)
from title_score import load_cfg, call_judge, DIMS  # noqa

GEN_PROMPT = """你是中文出版编辑，替一套「英语学习连载小说」定书名。每本 8 章、约 1.5 万字，读者是初高中学生，题材见下。

给出的材料是这本书正文的开头与结尾节选。请做两件事：

【一】写一句 story_spine：30 字以内，说清「谁、要做什么、卡在哪」，必须出现一个具体物象，不许写成主题词。

【二】给 8 个候选书名，JSON 字段 titles，每项 {"t": 书名, "why": 理由}。
  why 里必须引用正文原话 3–8 字（放在“”里），证明这个书名落在真实物象上。

书名硬规则（违反即废）：
1. 只能 2–5 个汉字，不许带标点。
2. 禁止编号腔：第X夜 / 第X层 / 第X日 / 第X座 / 第X年 这类可替换的序号一律不许。
3. 禁止虚词与套语：之前、之后、那一年、最后一页、之外、之上、之下、重来、错位、未眠、不熄、长明、有光、不语、初开。
4. 8 个之间句式必须不同：至少覆盖 状态句、动宾句、疑问句、名词短语、人物称呼 五类，不许 8 个都同一个模板。
5. 不许用题材大词充当书名：修仙里的宗门、灵根、剑意、道心；都市里的逆袭、人生；重生里的命运、遗憾。
6. 好名字要让人想问一句具体的话。想不出会问什么的，重写。

只输出 JSON：
{"story_spine":"…","titles":[{"t":"…","why":"…"}, …]}"""


def digest(stem):
    p = os.path.join(os.path.dirname(BASE), "books", stem + ".md")
    if not os.path.exists(p):
        return ""
    txt = open(p, encoding="utf-8").read()
    # 去掉表头元信息
    body = re.sub(r"^#[^\n]*\n(?:>[^\n]*\n)+", "", txt).strip()
    chs = re.split(r"\n#{1,3}\s*第\s*\d+\s*章[^\n]*\n", body)
    if len(chs) < 3:
        chs = re.split(r"\n#{1,3}[^\n]*\n", body)
    chs = [c.strip() for c in chs if len(c.strip()) > 200]
    head = chs[0][:900] if chs else body[:900]
    tail = chs[-1][-500:] if chs else body[-500:]
    return "【开头】" + head + "\n\n【结尾】" + tail


def gen_one(task, key, url, model):
    stem, genre = task
    d = digest(stem)
    if not d:
        return stem, None
    msg = [{"role": "user", "content": GEN_PROMPT + "\n\n题材：%s\n书名旧稿：%s\n\n%s" % (genre, stem, d)}]
    body = json.dumps({"model": model, "messages": msg, "temperature": 0.85, "max_tokens": 1800}).encode()
    import urllib.request
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer " + key})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                data = json.loads(r.read().decode())
            txt = data["choices"][0]["message"]["content"]
            m = re.search(r"\{[\s\S]*\}", txt)
            obj = json.loads(m.group(0))
            # 硬过滤
            bad = re.compile(r"第[一二三四五六七八九十百千\d]+(夜|层|日|座|年|天|次|回|章)|之前|之后|那一年|最后一页|之外|之上|之下|重来|错位|未眠|不熄|长明|有光|不语|初开")
            ok = []
            seen = set()
            for it in obj.get("titles", []):
                t = str(it.get("t", "")).strip().strip("《》")
                if not (2 <= len(t) <= 5):
                    continue
                if bad.search(t) or t in seen:
                    continue
                seen.add(t)
                ok.append({"t": t, "why": it.get("why", "")})
            obj["titles"] = ok
            return stem, obj
        except Exception as e:
            if attempt == 2:
                return stem, {"error": str(e)[:200]}
    return stem, None


def score_one(stem, obj, foreign, genre, key, url, model):
    its = []
    for c in obj["titles"]:
        its.append({"title": c["t"], "spine": obj["story_spine"], "genre": genre})
        its.append({"title": c["t"], "spine": foreign, "genre": genre})
    payload = [dict(it, id=i) for i, it in enumerate(its, 1)]
    for attempt in range(3):
        try:
            res = call_judge(payload, key, url, model)
            by = {r["id"]: r for r in res}
            rows = []
            for i, c in enumerate(obj["titles"]):
                a = by.get(2 * i + 1, {}).get("scores", {})
                b = by.get(2 * i + 2, {}).get("scores", {})
                if not a or not b:
                    continue
                avg = sum(a.get(d, 0) for d in DIMS) / len(DIMS)
                rows.append({"title": c["t"], "why": c["why"], "avg": round(avg, 2),
                             "fid_own": a.get("fidelity"), "fid_other": b.get("fidelity"),
                             "delta": (a.get("fidelity") or 0) - (b.get("fidelity") or 0),
                             "scores": a})
            # 排序：先硬门槛，再综合分
            for r in rows:
                r["pass"] = r["avg"] >= 3.6 and (r["fid_own"] or 0) >= 4 and r["delta"] >= 2
                r["sort"] = r["avg"] + 0.6 * max(0, r["delta"])
            rows.sort(key=lambda x: (-x["pass"], -x["sort"]))
            return stem, rows
        except Exception as e:
            if attempt == 2:
                return stem, [{"error": str(e)[:200]}]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--genre", default="修仙")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--only-gen", action="store_true")
    ap.add_argument("--only-score", action="store_true")
    args = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    key, url, model = load_cfg()
    if not key:
        print("缺少评委密钥"); return 1

    # 待处理书单
    stems = []
    for f in sorted(os.listdir(os.path.join(os.path.dirname(BASE), "books"))):
        if not f.endswith(".md"):
            continue
        stem = f[:-3]
        parts = stem.split("_")
        if len(parts) >= 3 and (args.genre == "all" or parts[1] == args.genre):
            stems.append((stem, parts[1]))
    print("书数：%d（%s）" % (len(stems), args.genre))
    cache = os.path.join(OUT, "cand_%s.json" % args.genre)
    data = {}
    if os.path.exists(cache):
        data = json.load(open(cache, encoding="utf-8"))

    if not args.only_score:
        todo = [s for s in stems if s[0] not in data or "error" in (data.get(s[0]) or {})]
        print("待生成：%d" % len(todo))
        lock = threading.Lock()
        done = [0]

        def job(s):
            r = gen_one(s, key, url, model)
            with lock:
                data[r[0]] = r[1]
                done[0] += 1
                if done[0] % 10 == 0:
                    print("  gen %d/%d" % (done[0], len(todo)), flush=True)
                    json.dump(data, open(cache, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        with ThreadPoolExecutor(args.workers) as ex:
            list(ex.map(job, todo))
        json.dump(data, open(cache, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    if args.only_gen:
        return 0

    # 打分：foreign spine 取同题材另一本
    spines = [(k, v["story_spine"]) for k, v in data.items() if v and v.get("story_spine")]
    order = {k: i for i, (k, _) in enumerate(spines)}
    scache = os.path.join(OUT, "score_%s.json" % args.genre)
    scores = json.load(open(scache, encoding="utf-8")) if os.path.exists(scache) else {}
    todo = [(k, v) for k, v in data.items() if v and v.get("titles") and k not in scores]
    print("待打分：%d" % len(todo))

    def job2(kv):
        k, v = kv
        idx = order.get(k, 0)
        fk, fs = spines[(idx + 7) % len(spines)]
        genre = k.split("_")[1]
        if fk == k:
            fk, fs = spines[(idx + 11) % len(spines)]
        r = score_one(k, v, fs, genre, key, url, model)
        return k, r[1]

    lock = threading.Lock()
    done = [0]
    def wrap(kv):
        k, rows = job2(kv)
        with lock:
            scores[k] = rows
            done[0] += 1
            if done[0] % 10 == 0:
                print("  score %d/%d" % (done[0], len(todo)), flush=True)
                json.dump(scores, open(scache, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    with ThreadPoolExecutor(args.workers) as ex:
        list(ex.map(wrap, todo))
    json.dump(scores, open(scache, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # 短名单 CSV
    csvp = os.path.join(OUT, "短名单_%s.csv" % args.genre)
    n_ok = 0
    with open(csvp, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["书号", "题材", "旧书名", "故事内核", "新书名1", "分", "Δ", "新书名2", "分", "Δ", "新书名3", "分", "Δ", "理由1"])
        for k in sorted(scores, key=lambda x: int(x.split("_")[0])):
            rows = [r for r in scores[k] if "error" not in r]
            if not rows:
                continue
            sp = data.get(k, {}).get("story_spine", "")
            top = rows[:3]
            cells = []
            for r in top:
                cells += [r["title"], r["avg"], r["delta"]]
            while len(cells) < 9:
                cells.append("")
            if rows and rows[0].get("pass"):
                n_ok += 1
            w.writerow([k.split("_")[0], k.split("_")[1], "_".join(k.split("_")[2:]), sp] + cells + [top[0]["why"] if top else ""])
    print("过门槛：%d / %d，短名单 → %s" % (n_ok, len(scores), csvp))
    return 0


if __name__ == "__main__":
    sys.exit(main())
