#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""多题材任务包生成：一本 ≥1500 词书 → 目标 5 题材各一部（每组词不重叠）。

复用 agent_prep 的选词/清洗/CEFR 定级/8 章轮转调度。

用法：
  python agent_prep_multi.py --plan      # 只打印计划，不写文件
  python agent_prep_multi.py --run       # 生成任务包
"""
from __future__ import annotations
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))
from cefr import level_of, words_for, per_chapter_cap, CHAPTERS, REPEAT  # noqa: E402
from agent_prep import candidates, usable, clean_gloss  # noqa: E402

SYL = ROOT / "services" / "api" / "data" / "syllabus"
WORK = HERE / "_llm_work"
INDEX = HERE / "books_index.json"
TASK_DIR = WORK / "agent_tasks"

TARGET_GENRES = ["修仙", "穿越", "都市", "末世", "重生"]

TITLE_WORDS = {
    "修仙": (["石阶", "灵田", "剑冢", "丹房", "云海", "洞天", "药园", "符箓", "玄铁", "青灯", "寒潭", "古碑"],
             ["之上", "之外", "初开", "之下", "之后", "未眠", "有光", "不语", "不熄", "长明"]),
    "穿越": (["隔世", "错位", "借来", "归途", "旧朝", "异乡", "灯下", "渡口", "前尘", "断桥", "远山", "旧梦"],
             ["之前", "之后", "那年", "有信", "不还", "未晚", "重逢", "无声", "再书", "落子"]),
    "都市": (["地铁", "天台", "雨夜", "便利店", "写字楼", "末班", "旧巷", "霓虹", "出租屋", "楼下", "街角", "夜班"],
             ["之后", "之前", "以外", "有光", "未眠", "不语", "打烊", "灯火", "微凉", "再开"]),
    "末世": (["荒原", "避难所", "断电", "余晖", "铁门", "灰烬", "幸存", "水源", "哨站", "长夜", "废墟", "围城"],
             ["之后", "之外", "第七日", "未落", "有光", "不熄", "以北", "重开", "无声", "守望"]),
    "重生": (["十年前", "那年", "旧路", "回到", "重来", "第二次", "醒来", "错过", "再见", "那一天", "错位", "旧日"],
             ["之后", "之前", "以后", "有雨", "未晚", "的人", "那一年", "再说", "的选择", "重启"]),
}

VULGAR = {"asshole", "arse", "bastard", "bitch", "damn", "shit", "fuck", "crap", "dick",
          "piss", "slut", "whore", "sucks", "hell", "ahem", "amen", "babe", "bail", "bald",
          "bend", "abandon"}
NAME_END = re.compile(r"(名|人名|姓氏)$")


def cleaned_words(book: dict) -> list:
    out = []
    for w in candidates(book):
        word = w["word"]
        if word in VULGAR:
            continue
        if NAME_END.search(w["gloss"]) or re.search(r"[娅莉丽莎贝卡尔顿]", w["gloss"][-2:]):
            continue
        g = re.sub(r"\s+", " ", w["gloss"]).strip()
        parts = [p.strip() for p in re.split(r"[;,，；/]", g) if p.strip()]
        if parts:
            g = parts[0]
        g = re.sub(r"[（(].*?[)）]", "", g).strip()
        m = re.match(r"[\u4e00-\u9fff]{1,6}", g)
        g = m.group(0) if m else ""
        if not g or len(g) > 6:
            continue
        out.append({"word": word, "gloss": g, "topic": w["topic"]})
    return out


def interleave(words: list) -> list:
    """按 topic 轮转排序，使相邻词 topic 多样。"""
    by = {}
    for w in words:
        by.setdefault(w["topic"], []).append(w)
    order = []
    while any(by[t] for t in by):
        for t in by:
            if by[t]:
                order.append(by[t].pop(0))
    return order


def split_groups(words: list, n: int, size: int) -> list:
    groups = [[] for _ in range(n)]
    for i, w in enumerate(interleave(words)):
        g = i % n
        if len(groups[g]) >= size:
            for j in range(n):
                if len(groups[j]) < size:
                    g = j
                    break
            else:
                break
        groups[g].append(w)
    return groups


def make_slots(words: list) -> dict:
    slots = {}
    for i, w in enumerate(words):
        skip = (i % CHAPTERS) + 1
        slots[w["word"]] = [c for c in range(1, CHAPTERS + 1) if c != skip]
    return slots


def build_task(novel: dict, word: dict, genre: str, book: dict, level: str, cap: int,
               words: list, title: str) -> dict:
    words = sorted(words, key=lambda w: (len(w["word"]), w["word"]))
    slots = make_slots(words)
    first = {w["word"]: min(slots[w["word"]]) for w in words}
    gloss = {w["word"]: w["gloss"] for w in words}
    per_ch = []
    for c in range(1, CHAPTERS + 1):
        ch_words = []
        for w in words:
            if c in slots[w["word"]]:
                ch_words.append({
                    "word": w["word"], "gloss": gloss[w["word"]],
                    "first": first[w["word"]] == c,
                    "mark": (f'【{w["word"]} {gloss[w["word"]]}】' if first[w["word"]] == c
                             else f'{w["word"]}【{gloss[w["word"]]}】'),
                })
        ch_words.sort(key=lambda x: (not x["first"], len(x["word"]), x["word"]))
        per_ch.append({"no": c, "n_words": len(ch_words), "words": ch_words})
    file = word["file"]
    return {
        "file": file, "book_id": novel["book_id"], "book_title": book.get("title", ""),
        "novel_title": title, "genre": genre, "level": level, "cap": cap,
        "target_words": words_for(level), "actual_words": len(words),
        "chapters": CHAPTERS, "repeat": REPEAT, "per_chapter": per_ch, "all_words":
        [{"word": w["word"], "gloss": gloss[w["word"]], "first_ch": first[w["word"]]}
         for w in words],
    }


class TitleGen:
    def __init__(self, used):
        self.used = set(used)

    def get(self, genre: str):
        w1s, w2s = TITLE_WORDS[genre]
        for a in w1s:
            for b in w2s:
                t = a + b
                if t not in self.used:
                    self.used.add(t)
                    return t
        base = w1s[0]
        k = 2
        while f"{base}{k}" in self.used:
            k += 1
        t = f"{base}{k}"
        self.used.add(t)
        return t


def main() -> None:
    plan_only = "--plan" in sys.argv
    idx = json.loads(INDEX.read_text(encoding="utf-8"))
    novels = idx["novels"]
    used_titles = {n["novel_title"] for n in novels}
    titles = TitleGen(used_titles)

    sizes = {}
    books = {}
    for n in novels:
        p = SYL / f"{n['book_id']}.json"
        if not p.exists():
            continue
        d = json.loads(p.read_text(encoding="utf-8"))
        books[n["book_id"]] = d
        sizes[n["book_id"]] = len(d.get("words") or [])

    # 每本大词书现有题材
    have = {}
    for n in novels:
        if sizes.get(n["book_id"], 0) >= 1500:
            have.setdefault(n["book_id"], set()).add(n["genre"])

    BIG = sorted({n["book_id"] for n in novels if sizes.get(n["book_id"], 0) >= 1500})
    seq = 122
    total = 0
    report = []
    for bid in BIG:
        novel = next(n for n in novels if n["book_id"] == bid)
        book = books[bid]
        level = level_of(book)
        cap = per_chapter_cap(level)
        tgt = words_for(level)
        cw = cleaned_words(book)
        need_genres = [g for g in TARGET_GENRES if g not in have.get(bid, set())]
        if not need_genres:
            continue
        groups = split_groups(cw, len(need_genres), tgt)
        for g, gw in zip(need_genres, groups):
            if len(gw) < max(8, tgt // 2):
                continue
            title = titles.get(g)
            file = f"{seq:03d}_{g}_{title}.md"
            task = build_task(novel, {"file": file}, g, book, level, cap, gw, title)
            report.append((file, bid, sizes[bid], level, g, len(gw), cap))
            if not plan_only:
                TASK_DIR.mkdir(parents=True, exist_ok=True)
                (TASK_DIR / (file.replace(".md", ".json"))).write_text(
                    json.dumps(task, ensure_ascii=False, indent=2), encoding="utf-8")
            seq += 1
            total += 1
    print(f"计划/生成 {total} 个任务包")
    from collections import Counter
    print("题材分布:", dict(Counter(r[4] for r in report)))
    print("等级分布:", dict(Counter(r[3] for r in report)))
    for r in report[:8]:
        print("  ", r[0], "| 词书", r[1], r[2], "词 |", r[3], "|", r[4], "|", r[5], "词 | 上限", r[6])


if __name__ == "__main__":
    main()
