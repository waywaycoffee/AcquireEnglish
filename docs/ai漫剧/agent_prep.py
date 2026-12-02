#!/usr/bin/env python3
"""Agent 驱动管线 - 步骤 1：准备写作任务包。

本地没有可供脚本调用的 LLM API，改由 WorkBuddy 混元模型（agent 本身）
直接写正文。本脚本负责所有可规则化的部分：

- 读词书 → CEFR 定级 → 选词（按词书）
- 8 章跨章调度：每词跨 7 章各出现 1 次（跳过 1 章），轮转均衡
- 每章不同词数 = W*7/8 <= CEFR 上限
- 输出写作任务包 JSON（每章词表 + 标注形态）

用法：
  python docs/ai漫剧/agent_prep.py <file.md>            # 单本
  python docs/ai漫剧/agent_prep.py --all                # 全部
  python docs/ai漫剧/agent_prep.py --all --pending      # 列出待写任务
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))

from cefr import level_of, words_for, per_chapter_cap, CHAPTERS, REPEAT  # noqa: E402

SYL = ROOT / "services" / "api" / "data" / "syllabus"
WORK = HERE / "_llm_work"

INDEX = HERE / "books_index.json"
TASK_DIR = WORK / "agent_tasks"
ART_DIR = WORK / "agent_drafts"


def load_index() -> dict:
    return json.loads(INDEX.read_text(encoding="utf-8"))


def find_novel(name: str) -> dict | None:
    for n in load_index()["novels"]:
        if n["file"] == name or n["file"].startswith(name):
            return n
    return None


def schedule(words: list[dict], chapters: int = CHAPTERS, repeat: int = REPEAT) -> dict:
    """轮转调度：每个词跳过 1 章，在其余 7 章各出现 1 次。
    章号从 1 开始，skip 取 1..chapters。保证每章词数均衡 <= cap。"""
    slots: dict[str, list[int]] = {}
    for i, w in enumerate(words):
        skip = (i % chapters) + 1
        slots[w["word"]] = [c for c in range(1, chapters + 1) if c != skip]
    return slots


# ---------------------------------------------------------------- 选词（复用 rewrite_llm 的过滤，若不可用则内置）
STOP = set("""the a an of to in on at for and or but if is are was were be been being
have has had do does did will would can could may might must shall should
this that these those it its he she they them his her their as so than then
not no yes very much many more most some any every each other another same
all both few little own such only just also too now here there when where why how what which who whom whose
""".split())
NAME_HINT = re.compile(r"(女子名|男子名|人名|姓氏|地名|（.*名）|\(.*名\)|的简称)")


def clean_gloss(raw: str) -> str:
    g = (raw or "").split(";")[0].split(",")[0].strip()
    g = re.sub(r"\[.*?\]", "", g)
    g = re.sub(r"\b(n|v|vt|vi|a|adj|ad|adv|prep|conj|pron)\.", "", g).strip(" .、，,")
    g = re.sub(r"（.*?）|\(.*?\)", "", g).strip()
    return g


def usable(entry: dict) -> bool:
    w = (entry.get("word") or "").strip()
    raw = entry.get("gloss") or ""
    if not w or not raw:
        return False
    if w != w.lower():
        return False
    if re.fullmatch(r"[a-zA-Z]+", w):
        if not (4 <= len(w) <= 10):
            return False
    else:
        toks = w.split()
        if not (2 <= len(toks) <= 4) or not (4 <= len(w) <= 24):
            return False
        if not all(re.fullmatch(r"[a-zA-Z][a-zA-Z'-]*", t) for t in toks):
            return False
    if w in STOP:
        return False
    if NAME_HINT.search(raw):
        return False
    g = clean_gloss(raw)
    if not g or len(g) > 7 or g in ("无", "—", "-"):
        return False
    if re.fullmatch(r"[a-zA-Z\s]+", g):
        return False
    return True


def candidates(book: dict) -> list[dict]:
    out, seen = [], set()
    for e in book["words"]:
        if not usable(e):
            continue
        w = e["word"].strip()
        if w in seen:
            continue
        seen.add(w)
        out.append({"word": w, "gloss": clean_gloss(e["gloss"]),
                    "topic": e.get("topic") or "other"})
    return out


def prep(novel: dict) -> dict:
    name = novel["file"]
    book = json.loads((SYL / f"{novel['book_id']}.json").read_text(encoding="utf-8"))
    level = level_of(book)
    cap = per_chapter_cap(level)
    target = words_for(level)
    cands = candidates(book)

    # 选词：剔除粗俗/噪音词，清洗释义，按 topic 轮转取词保证多样性
    VULGAR = {"asshole", "arse", "bastard", "bitch", "damn", "shit", "fuck",
              "crap", "dick", "piss", "slut", "whore", "sucks", "hell",
              "ahem", "amen", "babe", "bail", "bald", "bend", "abandon"}
    NAME_END = re.compile(r"(名|人名|姓氏)$")
    cleaned = []
    for w in cands:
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
        cleaned.append({"word": word, "gloss": g, "topic": w["topic"]})

    groups: dict[str, list[dict]] = {}
    for w in cleaned:
        groups.setdefault(w["topic"], []).append(w)
    for v in groups.values():
        v.sort(key=lambda x: (abs(len(x["word"]) - 6), x["word"]))
    topics = [t for t in groups if groups[t]]
    words, ti = [], 0
    while len(words) < target and any(groups[t] for t in topics):
        t = topics[ti % len(topics)]
        if groups[t]:
            words.append(groups[t].pop(0))
        ti += 1
    words = words[:target]
    words.sort(key=lambda w: (len(w["word"]), w["word"]))
    if not words:
        return {}

    slots = schedule(words)
    first = {w["word"]: min(slots[w["word"]]) for w in words}
    gloss = {w["word"]: w["gloss"] for w in words}

    per_ch = []
    for c in range(1, CHAPTERS + 1):
        ch_words = []
        for w in words:
            if c in slots[w["word"]]:
                ch_words.append({
                    "word": w["word"],
                    "gloss": gloss[w["word"]],
                    "first": first[w["word"]] == c,
                    "mark": (f"【{w['word']} {gloss[w['word']]}】" if first[w["word"]] == c
                             else f"{w['word']}【{gloss[w['word']]}】"),
                })
        ch_words.sort(key=lambda x: (not x["first"], len(x["word"]), x["word"]))
        per_ch.append({"no": c, "n_words": len(ch_words), "words": ch_words})

    task = {
        "file": name,
        "book_id": novel["book_id"],
        "book_title": book.get("title", ""),
        "novel_title": novel.get("novel_title", ""),
        "genre": novel["genre"],
        "level": level,
        "cap": cap,
        "target_words": target,
        "actual_words": len(words),
        "chapters": CHAPTERS,
        "repeat": REPEAT,
        "per_chapter": per_ch,
        "all_words": [{"word": w["word"], "gloss": gloss[w["word"]], "first_ch": first[w["word"]]} for w in words],
    }

    TASK_DIR.mkdir(parents=True, exist_ok=True)
    ART_DIR.mkdir(parents=True, exist_ok=True)
    out = TASK_DIR / (name.replace(".md", ".json"))
    out.write_text(json.dumps(task, ensure_ascii=False, indent=2), encoding="utf-8")
    return task


def main() -> None:
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return

    if args[0] == "--all":
        novels = load_index()["novels"]
        pending = "--pending" in args
        tasks = []
        for n in novels:
            t = prep(n)
            if t:
                tasks.append(t)
        print(f"已准备 {len(tasks)} 个任务包 → {TASK_DIR}")
        if pending:
            for t in tasks:
                draft = ART_DIR / t["file"].replace(".md", ".draft.md")
                state = "已写" if draft.exists() else "待写"
                print(f"  [{state}] {t['file']} | {t['level']} | {t['actual_words']}词 | {t['cap']}上限")
        return

    name = args[0]
    if not name.endswith(".md"):
        name += ".md"
    n = find_novel(name)
    if not n:
        print(f"未找到: {name}")
        return
    t = prep(n)
    if not t:
        print(f"{name}: 无可用候选词，保留规则稿")
        return
    print(f"任务包: {TASK_DIR / (n['file'].replace('.md', '.json'))}")
    print(f"  {t['genre']} | {t['level']} | {t['actual_words']}词 | 每章上限{t['cap']}")
    for c in t["per_chapter"]:
        marks = " ".join(w["word"] for w in c["words"][:12])
        print(f"  第{c['no']}章 {c['n_words']}词: {marks}...")


if __name__ == "__main__":
    main()
