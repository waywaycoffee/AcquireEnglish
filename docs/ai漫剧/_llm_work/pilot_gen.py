#!/usr/bin/env python3
"""20 部试点：先分配独有记号 → 写故事设计 → 分段逐章写作 → 过闸。

章节写作改成分段（每段 ≤8 个词、380–460 汉字），避免模型把 30 个词堆成清单。

  python3 pilot_gen.py --plan
  python3 pilot_gen.py --write 113_修仙_闭关的规矩
  python3 pilot_gen.py --write-all --workers 3
  python3 pilot_gen.py --check
"""
import argparse, json, math, os, re, sys, threading
from concurrent.futures import ThreadPoolExecutor
import urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from title_score import load_cfg

BASE = os.path.dirname(os.path.abspath(__file__))
TASKS = os.path.join(BASE, "agent_tasks")
PILOT = os.path.join(BASE, "pilot")
PLAN = os.path.join(PILOT, "plan")
os.makedirs(PLAN, exist_ok=True)

BOOKS = [
    "113_修仙_闭关的规矩", "148_修仙_石阶不语", "203_修仙_剑冢之下",
    "246_修仙_丹房之下", "379_修仙_药园之上",
    "099_末世_静默守夜", "107_末世_北门名单", "137_末世_荒原未落",
    "210_末世_断电之后", "305_末世_铁门第七日",
    "132_穿越_隔世之后", "174_穿越_错位之前", "247_穿越_借来不还",
    "320_穿越_旧朝之后", "446_穿越_渡口之前",
    "011_都市_三点的人", "100_都市_夜班的人", "175_都市_天台之后",
    "266_都市_便利店之前", "391_都市_旧巷之后",
]

POOL = {
    "修仙": ["竹扫帚", "竹筐", "豁口柴刀", "镐头", "磨刀石", "冷馍", "陶罐", "井绳",
             "铜钟", "油灯", "草鞋", "木牌", "石臼", "柴担", "瓦罐", "铁钳",
             "药锄", "布囊", "火折子", "蒲团", "石锁", "竹尺", "麻绳", "铁砧"],
    "末世": ["净水片", "铁皮罐头", "汽油桶", "手摇电筒", "绷带", "无线电", "沙袋",
             "蜡烛", "信号旗", "铁锹", "药盒", "水囊", "防风火柴", "铁钩", "绳索",
             "铁皮哨", "防尘面罩", "铝饭盒"],
    "穿越": ["铜钱", "油纸伞", "竹简", "绣囊", "木簪", "炭盆", "油灯", "瓦罐",
             "粗陶碗", "旧铜镜", "算盘珠", "麻布包", "青瓷盏", "铜锁", "蒲扇",
             "竹席", "火镰", "斗笠"],
    "都市": ["公交卡", "保温杯", "雨伞", "快递盒", "便利店小票", "门禁卡", "塑料袋",
             "旧车票", "充电线", "记事贴", "药盒", "折叠凳", "纸箱", "值班表",
             "收银条", "卷尺", "胶带", "号码牌"],
}
NUM = ["三年", "十七天", "九级", "四十二步", "第八次", "两更天", "三百二十粒",
       "十两", "六个人", "三遍", "七盏灯", "十九岁", "四更", "两个月", "第五道",
       "八千七百步", "二十一天", "四次", "十一人", "六百里", "九十九下", "两年半",
       "三十七块", "十二更", "五百钱", "十八天", "三次", "七十二级"]

PLAN_PROMPT = """你是一位出版编辑，正在给一本英语学习连载小说做「故事设计表」。读者是初高中学生，读小说顺便记单词。这本书共 8 章，每章约 1500–1700 汉字。

这本书原稿被查出问题：和另外几十本同一个模子倒出来的，句子可互相替换。现在重做，办法是**先给它两样全库唯一的东西，再让故事围着这两样长**：

- 物件：__OBJ__
- 数字/动作：__NUM__

要求：
1. 这两样必须真实用得上：物件至少出现在第 1、3、5、8 章，数字/动作至少出现在第 2、4、6、8 章，每次出现都推动情节。
2. 三个中文人物（姓名各不重复、身份有差异），一个埋到第 8 章才翻的反转。
3. 八章各有明确事件，不许写「翻本子、看纸、数数」这类空转段落。每章结尾要有具体的新麻烦。
4. 题材自洽：__GENRE__。现代物件（手机、屏幕、电话、电脑、汽车、西装等）除词表里明确给出的单词外，一律不许写进故事。

第 1 到第 8 章的英文词表（每章这些词都要有落点）：
__WORDS__

只输出 JSON：
{"characters":[{"name":"","role":"","want":""},…3个],
 "secret":"第 8 章才翻的反转，40 字内",
 "beats":["第1章：…",…8条，每条 25 字内，须写明本章物件与数字/动作怎么用],
 "title_hint":["三个 2–5 字候选书名，从物件与数字里长出来"]}"""

SEC_PROMPT = """你在写一本英语学习连载小说的第 __N__ 章，本章按顺序分 __TOT__ 段戏来写。现在写第 __S__ 段。

【故事设计表】
__BIBLE__

【前文结尾】
__PREV__

【这一段必须用掉的词，标记形态一个字都不许改】
__MARKS__

要求：
1. 写 380–460 个汉字，自然段 4–6 段。
2. 上面这 __CNT__ 个词全部用掉，每个只标一次。
3. 同一自然段里最多 2 个标注；相邻两个标注之间至少隔 40 个汉字。不许把词堆在一起，不许罗列。
4. 词要长在情节里：谁在做什么，此刻为什么需要它，用了有什么后果。
5. 禁止：罗列词表、分号串词、排比「想起X；想起Y」、把词念出来或抄出来、空洞句（「谁也没有动」「一切看上去都还正常」「X 还在原处」）。
6. 题材：__GENRE__。除本段词表自带的现代词，不许出现手机、屏幕、电话、电脑、咖啡、西装等现代物件。
7. 只输出正文，不要小标题、不要任何说明。

直接写第 __S__ 段正文。"""


def load_task(book):
    return json.load(open(os.path.join(TASKS, book + ".json"), encoding="utf-8"))


def pick_anchors(books):
    used_o, used_n = set(), set()
    out = {}
    for b in books:
        g = b.split("_")[1]
        po = POOL[g]
        idx = int(b.split("_")[0])
        o = next(x for k in range(len(po)) for x in [po[(idx + k) % len(po)]] if x not in used_o)
        n = next(x for k in range(len(NUM)) for x in [NUM[(idx * 3 + k) % len(NUM)]] if x not in used_n)
        used_o.add(o); used_n.add(n)
        out[b] = {"object": o, "number": n}
    return out


def chat(prompt, key, url, model, temp=0.9, max_tokens=1100, timeout=220):
    body = json.dumps({"model": model, "messages": [{"role": "user", "content": prompt}],
                       "temperature": temp, "max_tokens": max_tokens}).encode()
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", data=body,
                                 headers={"Content-Type": "application/json",
                                          "Authorization": "Bearer " + key})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())["choices"][0]["message"]["content"].strip()


def plan_book(book, anchors, key, url, model):
    d = load_task(book)
    g = d["genre"]
    words = ["第%d章：%s" % (pc["no"], "、".join(w["word"] for w in pc["words"]))
             for pc in d["per_chapter"]]
    p = (PLAN_PROMPT.replace("__OBJ__", anchors["object"]).replace("__NUM__", anchors["number"])
         .replace("__GENRE__", g).replace("__WORDS__", "\n".join(words)))
    txt = chat(p, key, url, model, temp=0.9, max_tokens=1500, timeout=240)
    o = json.loads(re.search(r"\{[\s\S]*\}", txt).group(0))
    o.update({"book": book, "genre": g, "object": anchors["object"], "number": anchors["number"]})
    json.dump(o, open(os.path.join(PLAN, book + ".json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    return book, o


def bible_of(book):
    plan = json.load(open(os.path.join(PLAN, book + ".json"), encoding="utf-8"))
    return plan, "物件：%s\n数字/动作：%s\n人物：%s\n反转：%s\n八章设计：\n%s" % (
        plan["object"], plan["number"],
        "；".join("%s（%s，想%s）" % (c["name"], c["role"], c["want"]) for c in plan["characters"]),
        plan["secret"], "\n".join(plan["beats"]))


def section_ranges(nw, per=8):
    k = max(1, math.ceil(nw / per))
    size = math.ceil(nw / k)
    return [(i * size, min(nw, (i + 1) * size)) for i in range(k)]


def write_section(book, n, si, tot, lo, hi, prev, key, url, model):
    d = load_task(book)
    plan, bible = bible_of(book)
    ws = d["per_chapter"][n - 1]["words"][lo:hi]
    marks = "\n".join("%s （%s）" % (w["mark"], "首现" if w["first"] else "复现") for w in ws)
    p = (SEC_PROMPT.replace("__BIBLE__", bible).replace("__PREV__", prev[-320:] or "（本章开头）")
         .replace("__MARKS__", marks).replace("__N__", str(n)).replace("__S__", str(si))
         .replace("__TOT__", str(tot)).replace("__CNT__", str(len(ws)))
         .replace("__GENRE__", d["genre"]))
    return chat(p, key, url, model, temp=0.92, max_tokens=1100)


def validate(book, n, txt):
    pc = load_task(book)["per_chapter"][n - 1]
    hz = len(re.findall(r"[\u4e00-\u9fa5]", txt))
    paras = [p for p in txt.split("\n") if p.strip()]
    mx = max((len(re.findall(r"【", p)) for p in paras), default=0)
    miss = [w["mark"] for w in pc["words"] if txt.count(w["mark"]) == 0]
    dup = [w["mark"] for w in pc["words"] if txt.count(w["mark"]) > 1]
    return {"hz": hz, "mx": mx, "paras": len(paras), "miss": miss, "dup": dup,
            "ok": hz >= 1400 and mx <= 2 and not miss and not dup}


def write_one(book, n, key, url, model):
    d0 = load_task(book)
    ws = d0["per_chapter"][n - 1]["words"]
    rng = section_ranges(len(ws))
    prev = ""
    if n > 1:
        fp = os.path.join(PILOT, "%s.ch%02d.md" % (book, n - 1))
        if os.path.exists(fp):
            prev = open(fp, encoding="utf-8").read()[-320:]
    parts = []
    for si, (lo, hi) in enumerate(rng, 1):
        seg = ws[lo:hi]
        part = ""
        for a in range(3):
            try:
                part = write_section(book, n, si, len(rng), lo, hi, prev, key, url, model)
            except Exception as e:
                print("   ! sec %s ch%d s%d %s" % (book.split("_")[0], n, si, str(e)[:40]))
                continue
            miss = [w["mark"] for w in seg if w["mark"] not in part]
            mx = max((len(re.findall(r"【", x)) for x in part.split("\n") if x.strip()), default=0)
            hz = len(re.findall(r"[\u4e00-\u9fa5]", part))
            if not miss and mx <= 2 and hz >= 300:
                break
            part = ""
        prev = (prev[:260] + (part or ""))[-600:]
        parts.append(part)
    txt = "\n\n".join(parts)
    f = os.path.join(PILOT, "%s.ch%02d.md" % (book, n))
    open(f, "w", encoding="utf-8").write(txt.strip() + "\n")
    return f, validate(book, n, txt)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", action="store_true")
    ap.add_argument("--write")
    ap.add_argument("--write-all", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--workers", type=int, default=3)
    a = ap.parse_args()
    key, url, model = load_cfg()
    anchors = pick_anchors(BOOKS)
    json.dump(anchors, open(os.path.join(PILOT, "锚点分配.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)

    if a.plan:
        todo = [b for b in BOOKS if not os.path.exists(os.path.join(PLAN, b + ".json"))]
        print("待设计 %d" % len(todo))
        with ThreadPoolExecutor(a.workers) as ex:
            for b, o in ex.map(lambda b: plan_book(b, anchors[b], key, url, model), todo):
                print("  ✓", b, "|", " / ".join(o.get("title_hint", [])))
        return

    if a.check:
        rows = []
        for b in BOOKS:
            okn = 0
            for n in range(1, 9):
                f = os.path.join(PILOT, "%s.ch%02d.md" % (b, n))
                if os.path.exists(f):
                    okn += validate(b, n, open(f, encoding="utf-8").read())["ok"]
            rows.append((b, okn))
        for b, k in rows:
            print("%-22s %d/8" % (b, k))
        print("合计达标 %d / %d 章" % (sum(k for _, k in rows), 8 * len(rows)))
        return

    books = [a.write] if a.write else BOOKS

    def job(b):
        bad = 0
        for n in range(1, 9):
            try:
                f, v = write_one(b, n, key, url, model)
            except Exception as e:
                print("  ✗", b, n, str(e)[:60]); bad += 1; continue
            if not v["ok"]:
                bad += 1
                print("  ✗ %s ch%d 字%d 峰%d 漏%d 重%d" % (b.split("_")[0], n,
                      v["hz"], v["mx"], len(v["miss"]), len(v["dup"])))
        print("  ✓ %s 完成，未达标 %d/8" % (b.split("_")[0], bad))

    with ThreadPoolExecutor(a.workers if a.write_all else 1) as ex:
        list(ex.map(job, books))


if __name__ == "__main__":
    sys.exit(main())
