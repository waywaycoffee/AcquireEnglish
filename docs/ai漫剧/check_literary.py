# -*- coding: utf-8 -*-
"""融入式文学性验收器 v1

现有 verify.py 只查硬指标（字数/词覆盖/标注/跨章），不查文学性。
本工具专门检测「清单式堆词 / 排比想起 / 空洞句式 / 跨章复制粘贴」，
用于判定子代理重写稿是否真的达到 WRITING_GUIDE.md v2 的融入式标准。

用法:
  python check_literary.py                       # 扫描 books/*.md 全量成稿
  python check_literary.py 004_职场_会议室之前   # 扫描指定书名(支持多个)
  python check_literary.py --drafts <stem>       # 扫描 agent_drafts/<stem>.chNN.md
  python check_literary.py --json                # 机器可读输出
"""
import os
import re
import sys
import glob
import json
from collections import defaultdict

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

ROOT = os.path.dirname(os.path.abspath(__file__))
BOOKS = os.path.join(ROOT, "books")
DRAFTS = os.path.join(ROOT, "_llm_work", "agent_drafts")

# v2 第 6 条明令禁止的空洞句式
HOLLOW = [
    "这句话说出口就收不回来", "像石头落进水里", "谁也没有动",
    "这是他唯一记住的", "没有人再提", "一切看上去都还正常",
    "说不上来为什么", "谁也说不清", "像什么都没发生过",
]
# 清单式行的语言信号
LIST_HINT = [
    "一行行", "读下去", "念下去", "清单", "收录", "如下", "依次",
    "手册里", "第一页写着", "一页页", "接着是", "再往下", "词表",
    "许多", "很多", "这些词", "一个个",
]
# 词表区块标记（不参与正文统计）
BODY_END = ["\n## 词表", "\n## 词汇表", "\n## 核心词", "\n### 词表",
            "\n## 附录", "\n## 附：", "\n---\n"]


def body_of(text: str) -> str:
    cut = len(text)
    for mk in BODY_END:
        i = text.find(mk)
        if 0 < i < cut:
            cut = i
    text = text[:cut]
    return "\n".join(l for l in text.split("\n") if not l.startswith(">"))


def check(text: str) -> dict:
    body = body_of(text)
    lines = body.split("\n")
    hi, real_list, parallel = [], [], []
    for line in lines:
        n = line.count("【")
        if n >= 4:
            hi.append((n, line))
            if (any(h in line for h in LIST_HINT)
                    or line.count("、") >= 2 or line.count("；") >= 2):
                real_list.append((n, line))
        if line.count("想起") >= 2 and ("；" in line or line.count("想起") >= 3):
            parallel.append(line)
    hollow = sum(body.count(h) for h in HOLLOW)

    # 跨章复制粘贴：>=14 汉字的纯中文句子在 >=3 章重复出现
    chapters = re.split(r"\n##\s*第\s*\d+\s*章", body)
    chapters = chapters[1:] if len(chapters) > 1 else [body]
    seen = defaultdict(set)
    for ci, ch in enumerate(chapters):
        for s in re.split(r"[。！？\n]", ch):
            s = s.strip()
            if len(s) >= 14 and not re.search(r"[a-zA-Z]", s) and "【" not in s:
                seen[s].add(ci)
    dup = sorted([s for s, cs in seen.items() if len(cs) >= 3],
                 key=lambda s: -len(seen[s]))

    # 每章汉字数
    ch_han = []
    for ch in chapters:
        ch_han.append(len(re.findall(r"[\u4e00-\u9fff]", ch)))

    # AI 思考过程 / 提示词污染（模型把 analysis、Words to use 等元信息写进正文）
    POLLUTION = ["Here's a thinking process", "Here is a thinking process",
                 "Words to use:", "**Analyze User Feedback**", "**Deconstruct",
                 "I will write carefully", "Constraint to enforce strictly",
                 "让我思考", "思考过程如下"]
    polluted = sum(body.count(m) for m in POLLUTION)

    real_n, hi_n, par_n, dup_n = len(real_list), len(hi), len(parallel), len(dup)
    if polluted >= 1 or real_n >= 1 or hi_n >= 3 or dup_n >= 5:
        verdict = "FAIL"
    elif hi_n >= 1 or hollow >= 10 or par_n >= 2 or (ch_han and min(ch_han) < 1400):
        verdict = "WARN"
    else:
        verdict = "PASS"
    return {
        "verdict": verdict, "real_list": real_n, "hi_lines": hi_n,
        "parallel": par_n, "hollow": hollow, "dup_sents": dup_n,
        "polluted": polluted,
        "min_ch_han": min(ch_han) if ch_han else 0,
        "sample": (real_list or hi or [("", "")])[0][1][:90],
        "dup_sample": dup[0][:60] if dup else "",
    }


def scan_one(name: str, text: str):
    return name, check(text)


def main():
    args = [a for a in sys.argv[1:]]
    as_json = "--json" in args
    args = [a for a in args if a != "--json"]
    drafts_mode = "--drafts" in args
    if drafts_mode:
        args = [a for a in args if a != "--drafts"]

    items = []
    if drafts_mode:
        for stem in args:
            files = sorted(glob.glob(os.path.join(DRAFTS, stem + ".ch*.md")))
            text = "\n".join(open(f, encoding="utf-8").read() for f in files)
            items.append((stem + " (%d章)" % len(files), text))
    elif args:
        for a in args:
            p = a if a.endswith(".md") else os.path.join(BOOKS, a + ".md")
            if os.path.exists(p):
                items.append((os.path.basename(p)[:-3], open(p, encoding="utf-8").read()))
    else:
        for p in sorted(glob.glob(os.path.join(BOOKS, "*.md"))):
            items.append((os.path.basename(p)[:-3], open(p, encoding="utf-8").read()))

    results = [scan_one(n, t) for n, t in items]
    counts = defaultdict(int)
    for n, r in results:
        counts[r["verdict"]] += 1

    if as_json:
        print(json.dumps({"total": len(results), "counts": dict(counts),
                          "items": [{"name": n, **r} for n, r in results]},
                         ensure_ascii=False, indent=1))
        return

    print("扫描 %d 部 | PASS %d | WARN %d | FAIL %d" %
          (len(results), counts["PASS"], counts["WARN"], counts["FAIL"]))
    print("-" * 78)
    bad = [(n, r) for n, r in results if r["verdict"] != "PASS"]
    bad.sort(key=lambda x: (-x[1]["real_list"], -x[1]["hi_lines"], -x[1]["dup_sents"]))
    print("不达标明细（按真清单行数排序，最多列 30 部）:")
    for n, r in bad[:30]:
        print("  %-6s 清单%d 高密%d 排比%d 空洞%d 跨章重复%d | %s" %
              (r["verdict"], r["real_list"], r["hi_lines"], r["parallel"],
               r["hollow"], r["dup_sents"], n))
        if r["sample"]:
            print("          样例: %s" % r["sample"])
    if not bad:
        print("  全部达标。")

    # CSV 报告
    out = os.path.join(ROOT, "_llm_work", "literary_report.csv")
    with open(out, "w", encoding="utf-8-sig", newline="") as f:
        f.write("file,verdict,real_list,hi_lines,parallel,hollow,dup_sents,min_ch_han,sample\n")
        for n, r in results:
            s = r["sample"].replace('"', "'").replace(",", "，").replace("\n", " ")[:80]
            f.write('%s,%s,%d,%d,%d,%d,%d,%d,"%s"\n' %
                    (n, r["verdict"], r["real_list"], r["hi_lines"], r["parallel"],
                     r["hollow"], r["dup_sents"], r["min_ch_han"], s))
    print("-" * 78)
    print("报告已写入:", out)


if __name__ == "__main__":
    main()
