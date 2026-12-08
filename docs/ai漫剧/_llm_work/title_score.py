#!/usr/bin/env python3
"""书名评分器：把 WebNovelBench 的评委壳换成 5 维标题维度。

用法：
  python3 title_score.py --demo               # 内置对照组跑一遍
  python3 title_score.py --file items.json    # 自定义 [{"title":..,"spine":..,"genre":..}]

与 webnovel_score.py 的区别：
  - 正文 8 维（对白/跨场景等）对书名无效，换 5 维：忠实/缺口/张力/语言/记忆度
  - 增加"骨架题"负样本对照组，用于检验评委是否真能把模板题判低
  - 不做 4000 部网文正文分布的百分位归一（书名不适用），改为组内排名
"""
import argparse, json, os, re, sys, urllib.request

BASE = os.path.dirname(os.path.abspath(__file__))
CFG = os.path.join(BASE, "webnovelbench", "judge_config.json")
DIMS = ["fidelity", "gap", "tension", "language", "memorability"]
DIMS_CN = {"fidelity": "忠实度", "gap": "缺口强度", "tension": "张力",
           "language": "语言", "memorability": "记忆度"}

PROMPT = """你是中文出版编辑，给「英语学习连载小说」的书名打分。每本书 8 章、1.1–1.6 万字，读者是初高中学生。

对每条输入（书名 + 一句话故事内核 + 题材），按 5 个维度各打 1–5 分：

1. fidelity 忠实度：书名是否指向这个故事独有的东西。判据是替换测试——把书名换到同题材另一本书上如果照样成立，最多 2 分；只有这本书能用的，4–5 分。
2. gap 缺口强度：书名是否留下一个具体的、可被追问的未解问题。问不出具体问题的（例如只是在报数字），1–2 分；能立刻问出"谁/为什么/后来呢"的，4–5 分。
3. tension 张力：书名是否有第二层意思，或与故事结局形成错位/反差。直白同色的 2–3 分。
4. language 语言：2–5 字，音韵顺口，末字不落虚词；出现"第X夜/第X层/第X日/第X座"这类编号腔、或"之前/之后/那一年/之外/重来/错位"这类虚词，本维度直接 1 分。
5. memorability 记忆度：读一遍能否复述，是否容易被同批其他书名混淆。

只输出 JSON 数组，不要任何解释：
[{"id":1,"scores":{"fidelity":4,"gap":4,"tension":3,"language":4,"memorability":4},"note":"20 字内理由"}]

评分要敢打低分，不要默认给 3 分。以下是待评条目：
"""


def load_cfg():
    with open(CFG, encoding="utf-8") as f:
        cfg = json.load(f)
    return cfg.get("api_key") or os.environ.get("DEEPSEEK_API_KEY"), \
           cfg.get("url", "https://api.deepseek.com"), cfg.get("model", "deepseek-chat")


def call_judge(items, key, url, model, timeout=180):
    body = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": PROMPT + json.dumps(items, ensure_ascii=False, indent=1)}],
        "temperature": 0.2,
        "max_tokens": 3000,
    }).encode()
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json",
                                          "Authorization": "Bearer " + key})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.loads(r.read().decode())
    txt = data["choices"][0]["message"]["content"]
    m = re.search(r"\[[\s\S]*\]", txt)
    if not m:
        raise RuntimeError("评委未返回 JSON: " + txt[:300])
    return json.loads(m.group(0))


def demo_items():
    """A 组=标准 v2 样板；B 组=旧模板（编号腔/虚词）；C 组=纯文学短题。"""
    A = [
        ("阶下有人", "石阶底下埋着上一代守阶人的名字", "修仙"),
        ("阶上无灯", "山门封了灯，谁也不敢夜里上阶", "修仙"),
        ("石阶断了", "修阶的人把最后三十级凿掉了", "修仙"),
        ("凿石的人", "新弟子第一件差事是凿自己要走的路", "修仙"),
        ("扫阶人", "扫阶的老仆守着一个不能说的地方", "修仙"),
        ("夜半有脚步声", "没人上阶，声音却一级一级往上走", "修仙"),
        ("一线", "从阶顶漏下来的那道光是唯一的时刻表", "修仙"),
        ("石头不答", "问什么它都不答，只有答对才会响", "修仙"),
        ("少一垄", "每年收成总少一垄，账上却对得上", "修仙"),
        ("田外是荒", "田埂之外开始不算宗门的地", "修仙"),
        ("田上空着", "地是好地，就是种不出第二茬", "修仙"),
        ("夜里翻土", "白天没人来，土却天天是新的", "修仙"),
        ("土不吭声", "问它什么它都不说，只长东西", "修仙"),
        ("田头的火", "烧荒那晚，火没有按风的方向走", "修仙"),
        ("冢门", "冢门每十年开一次，只让进不让挑", "修仙"),
        ("剑归原处", "拔出来的剑，必须插回它原来的孔", "修仙"),
        ("半夜剑响", "没有风，冢里的剑自己在响", "修仙"),
        ("剑不认人", "剑挑人，不认谁是师兄", "修仙"),
        ("铸剑的火", "冢边的火不许熄，熄了要用人命续", "修仙"),
        ("笼门敞着", "金丝雀笼门开着却不肯飞，园里被删名的人也不肯走", "修仙"),
    ]
    B = [
        ("药园第七夜", "守药园的第一夜，弟子要认出园里所有活物", "修仙"),
        ("守山第一夜", "外门弟子第一年守山门，规矩只有三条", "修仙"),
        ("藏经阁第九层", "藏经阁最高一层不许外门弟子上", "修仙"),
        ("闭关第七日", "闭关七日，第七日必须出门或死在里面", "修仙"),
        ("剑冢第九座", "剑冢里第九座碑没有名字", "修仙"),
        ("磨剑十年", "一个人磨剑磨了十年才被允许出山", "修仙"),
        ("石阶之后", "石阶尽头是山门，山门后的事没人说过", "修仙"),
        ("灵田之外", "灵田之外不算宗门的地", "修仙"),
    ]
    C = [
        ("药园", "守药园的第一夜，弟子要认出园里所有活物", "修仙"),
        ("剑冢", "埋剑的地方，每十年开一次", "修仙"),
        ("丹房", "宗门炼丹的屋子，火不许灭", "修仙"),
        ("山门", "山门封了灯，谁也不敢夜里上阶", "修仙"),
    ]
    items = []
    for grp, arr in (("A_v2样板", A), ("B_旧模板", B), ("C_纯文学", C)):
        for t, s, g in arr:
            items.append({"title": t, "spine": s, "genre": g, "group": grp})
    for i, it in enumerate(items, 1):
        it["id"] = i
    return items


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--demo", action="store_true")
    ap.add_argument("--file")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    if args.file:
        items = json.load(open(args.file, encoding="utf-8"))
        for i, it in enumerate(items, 1):
            it["id"] = i
    else:
        items = demo_items()
    key, url, model = load_cfg()
    if not key:
        print("缺少评委密钥（webnovelbench/judge_config.json）")
        return 1
    payload = [{"id": it["id"], "title": it["title"], "spine": it["spine"], "genre": it["genre"]} for it in items]
    res = call_judge(payload, key, url, model)
    by_id = {r["id"]: r for r in res}
    rows = []
    for it in items:
        r = by_id.get(it["id"], {})
        sc = r.get("scores", {})
        avg = sum(sc.get(d, 0) for d in DIMS) / len(DIMS) if sc else 0
        rows.append({"group": it.get("group", ""), "title": it["title"], "avg": round(avg, 2),
                     "scores": sc, "note": r.get("note", "")})
    groups = {}
    for r in rows:
        groups.setdefault(r["group"] or "未分组", []).append(r)
    if args.json:
        print(json.dumps({"rows": rows}, ensure_ascii=False, indent=1))
        return 0
    print("%-12s %-16s %5s  %s" % ("组", "书名", "均分", "各维（忠/缺/张/语/记）"))
    for g, rs in groups.items():
        for r in sorted(rs, key=lambda x: -x["avg"]):
            sc = r["scores"]
            print("%-12s %-16s %5.2f  %s" % (g, r["title"], r["avg"],
                  "/".join(str(sc.get(d, "-")) for d in DIMS)))
        print("  → %s 均分 %.2f（n=%d）\n" % (g, sum(x["avg"] for x in rs) / len(rs), len(rs)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
