#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""053 逐章 mark 精确串校验：漏标/多标/形态错/行内标注数/超纲英文/禁句。"""
import json, re, os, sys

ROOT = "/Users/way/程序/acquireEnglish/docs/ai漫剧"
NAME = sys.argv[1] if len(sys.argv) > 1 else "053_逆袭_错题本以前"
d = json.load(open(os.path.join(ROOT, "_llm_work/agent_tasks", NAME + ".json"), encoding="utf-8"))

# 词表内允许的英文 token
pool = set()
for w in d["all_words"]:
    pool.add((w["word"] if isinstance(w, dict) else w).lower())

ok = True
for pc in d["per_chapter"]:
    no = pc["no"]
    fp = os.path.join(ROOT, "_llm_work/agent_drafts", "%s.ch%02d.md" % (NAME, no))
    if not os.path.exists(fp):
        print("ch%02d MISSING FILE" % no); ok = False; continue
    body = open(fp, encoding="utf-8").read()
    han = len(re.findall(r"[\u4e00-\u9fff]", body))
    marks = [w["mark"] for w in pc["words"]]
    probs = []
    for m in marks:
        c = body.count(m)
        if c == 0:
            probs.append("MISS %s" % m)
        elif c > 1:
            probs.append("DUP %s x%d" % (m, c))
    # 本章不该出现的词（不在本章列表里，但可能在词表里）
    ch_words = set(w["word"] if isinstance(w, dict) else w for w in pc["words"])
    for w in pool:
        if w in ch_words:
            continue
        # 任何形式出现都算泄漏（含未标注裸英文）
        if re.search(r"(?<![A-Za-z])" + re.escape(w) + r"(?![A-Za-z])", body, re.I):
            probs.append("LEAK(wrong-chapter or bare) %s" % w)
    # 残余裸英文（去掉标注后）
    t = re.sub(r"[A-Za-z][A-Za-z ]*?【[^】]*】", "", body)
    t = re.sub(r"【[^】]*】", "", t)
    bare = set(re.findall(r"[A-Za-z][A-Za-z']*", t))
    bare -= pool
    if bare:
        probs.append("BARE-EN %s" % ",".join(sorted(bare)))
    # 行内标注数
    maxline, bad = 0, ""
    for line in body.split("\n"):
        c = len(re.findall(r"【[a-zA-Z][^】]*】", line))
        if c > maxline:
            maxline, bad = c, line[:40]
    if maxline > 2:
        probs.append("LINE-MARKS %d: %s" % (maxline, bad))
    # 禁句
    bans = ["像石头落进水里", "谁也没有动", "一切看上去都还正常", "这是他唯一记住的",
            "这句话说出口就收不回来", "没有人再提", "还在原处", "一行行读下去", "念下去"]
    for b in bans:
        if b in body:
            probs.append("BAN-PHRASE %s" % b)
    # 嵌套标注
    if re.search(r"【[^】]*【", body):
        probs.append("NESTED-MARK")
    if re.search(r"】\s*【", body):
        probs.append("ADJACENT-MARK")
    status = "OK " if (han >= 1400 and not probs) else "FAIL"
    if status == "FAIL":
        ok = False
    print("ch%02d %s han=%d maxline=%d %s" % (no, status, han, maxline, "; ".join(probs)))
print("ALL OK" if ok else "HAS PROBLEMS")
