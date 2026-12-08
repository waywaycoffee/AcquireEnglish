#!/usr/bin/env python3
"""用缓存好的候选池继续登记独有记号（跳过建索引，快）。"""
import json, os, re, sys, glob, threading
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from title_score import load_cfg
from title_unique import PROMPT, call, BANNED, BOOKS, OUT


def main():
    genre = "修仙"
    key, url, model = load_cfg()
    pools = json.load(open(os.path.join(OUT, "pools_%s.json" % genre), encoding="utf-8"))
    p = os.path.join(OUT, "registry_%s.json" % genre)
    reg = json.load(open(p, encoding="utf-8")) if os.path.exists(p) else {}
    reg = {k: v for k, v in reg.items() if "error" not in v}
    taken = {v["object"]["name"] for v in reg.values()} | {v["number"]["name"] for v in reg.values()}
    todo = [k for k in sorted(pools) if k not in reg]
    print("已有 %d，待登记 %d" % (len(reg), len(todo)))
    lock = threading.Lock()

    def digest(stem):
        t = open(os.path.join(BOOKS, stem + ".md"), encoding="utf-8").read()
        body = re.sub(r"^#.*?\n(?:>[^\n]*\n)+", "", t)
        return body[:700] + " … " + body[-400:]

    def job(stem):
        for a in range(3):
            payload = {"候选词（统计筛出，含人名噪音）": pools[stem],
                       "原文节选": digest(stem),
                       "已被占用的记号": sorted(taken)[:120]}
            try:
                o = call(PROMPT, payload, key, url, model, temp=0.55 + a * 0.2)
                text = open(os.path.join(BOOKS, stem + ".md"), encoding="utf-8").read()
                ok = True
                for k in ("object", "number"):
                    q = (o.get(k) or {}).get("quote", "")
                    if not (4 <= len(q) <= 26) or q not in text:
                        ok = False
                nm = (o.get("object") or {}).get("name", "") + (o.get("number") or {}).get("name", "")
                if any(b in nm for b in BANNED) or not ok:
                    continue
                with lock:
                    reg[stem] = o
                    taken.add(o["object"]["name"]); taken.add(o["number"]["name"])
                    json.dump(reg, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
                return
            except Exception:
                if a == 2:
                    with lock:
                        reg[stem] = {"error": "x"}

    with ThreadPoolExecutor(5) as ex:
        list(ex.map(job, todo))
    json.dump(reg, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("总登记 %d / %d" % (len([1 for v in reg.values() if "error" not in v]), len(pools)))


if __name__ == "__main__":
    sys.exit(main())
