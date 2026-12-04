"""生成「状语从句（副词从句）」语法点的完整 pack（1 点 / 5 关 / 28 题）。

分工：三大从句的最后一块。名词从句当名词、定语从句修饰名词，状语从句修饰主句。
考点集中在：时间/条件/原因/让步/结果五类连词选择、**主将从现**、
以及四个高频禁区（because…so 不能连用、although…but 不能连用、
so + adj / such + n、not…until）。

    python3 build_adverbial_clause_pack.py --out ../pack.adverbial_clause.live.json
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

RULES = {
    "pass": {"min_accuracy": 0.6, "max_wrong": 3},
    "stars": {
        "three": {"max_wrong": 0, "max_hints": 0},
        "two": {"min_accuracy": 0.8},
        "one": {"min_accuracy": 0.6},
    },
    "unlock": {
        "level": "sequential",
        "boss": {"min_stars_each": 1, "min_avg_stars": 2.0},
        "point": {"require_prerequisites_mastered": True},
    },
    "review": {"wrong_item_intervals_days": [1, 3, 7, 14], "max_items_per_review_session": 10},
}

POINT_ID = "G-ADVERBIAL-CLAUSE"
EK = "error_kind:adverbial_clause"

TEACH_CARDS = [
    {
        "title": "状语从句按“连词”分类",
        "body_md": "状语从句修饰整个主句，连词一换，逻辑关系就换：\n\n"
        "| 类型 | 常用连词 |\n|---|---|\n"
        "| 时间 | when / while / as / before / after / until / as soon as |\n"
        "| 条件 | if / unless / as long as |\n"
        "| 原因 | because / since / as |\n"
        "| 让步 | although / though / even if / while |\n"
        "| 结果 | so … that / such … that |\n"
        "| 目的 | so that / in order that |\n\n"
        "三个易混点：\n\n"
        "- **when** 可指时间点也可指时间段；**while** 只指“在……期间”，常接进行时；\n"
        "- **until** 肯定句表示“一直到”，否定句 **not … until** 表示“直到……才”；\n"
        "- **unless** = if not，本身已含否定，不能再加 don't。",
        "examples": [
            {"en": "I will call you when I arrive.", "zh": "我到了就给你打电话。"},
            {"en": "He didn't go to bed until he finished his homework.", "zh": "他直到做完作业才睡。"},
            {"en": "Unless you hurry, you will be late.", "zh": "除非你快点，否则你会迟到。"},
        ],
        "pitfall": "unless 后面再加 don't，就变成双重否定，意思反了。",
    },
    {
        "title": "主将从现：时间/条件从句里不用 will",
        "body_md": "主句是将来时，**时间状语从句和条件状语从句要用一般现在时**表将来：\n\n"
        "- I **will call** you when I **arrive**.（不是 when I will arrive）\n"
        "- We **will start** as soon as the rain **stops**.\n"
        "- If it **rains** tomorrow, we **will stay** at home.\n\n"
        "适用连词：when / before / after / until / as soon as / if / unless。\n\n"
        "两个例外要记清：\n\n"
        "- 从句**表示意愿**时可以用 will：If you **will** help me, I can finish it.（你愿意帮我的话）\n"
        "- 宾语从句不受这条限制：I don't know when he **will** come.（这里 when 引导的是宾语从句）",
        "examples": [
            {"en": "I will call you when I arrive.", "zh": "我到了就给你打电话。"},
            {"en": "We will start as soon as the rain stops.", "zh": "雨一停我们就出发。"},
            {"en": "If it rains tomorrow, we will stay at home.", "zh": "如果明天下雨，我们就待在家里。"},
        ],
        "pitfall": "when 引导宾语从句时可以带 will；只有引导时间状语从句才用一般现在时。",
    },
    {
        "title": "四个高频禁区",
        "body_md": "**1. because 和 so 只能留一个**\n"
        "~~Because he was ill, so he didn't come.~~ → Because he was ill, he didn't come.\n\n"
        "**2. although / though 和 but 只能留一个**\n"
        "~~Although he was tired, but he kept working.~~ → Although he was tired, he kept working.\n\n"
        "**3. so + 形容词/副词 + that；such + 名词短语 + that**\n"
        "- The box is **so heavy** that I can't carry it.\n"
        "- It was **such a hot day** that we stayed indoors.\n"
        "- 名词前有 many / much / few / little 时仍用 so：so many people that…\n\n"
        "**4. not … until 的语序**\n"
        "He **didn't** go to bed **until** he finished his homework.（直到……才）",
        "examples": [
            {"en": "Because he was ill, he didn't come.", "zh": "因为他病了，所以没来。"},
            {"en": "The box is so heavy that I can't carry it.", "zh": "这个箱子太重了，我搬不动。"},
            {"en": "It was such a hot day that we stayed indoors.", "zh": "那天太热了，我们待在室内。"},
        ],
        "pitfall": "so 后面直接跟名词是错的：so a hot day 不成立，要么 so hot a day，要么 such a hot day。",
    },
]


def _span(iid: str, sentence: str, wrong: str) -> list[int]:
    pattern = r"(?<![A-Za-z])" + re.escape(wrong) + r"(?![A-Za-z])"
    found = list(re.finditer(pattern, sentence))
    assert len(found) == 1, f"{iid}: 片段命中 {len(found)} 次：{wrong}"
    return [found[0].start(), found[0].end()]


def choice(iid, stem, sentence, options, correct, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "choice", "difficulty": difficulty,
        "stem": stem,
        "payload": {"sentence": sentence,
                    "options": [{"id": a, "text": b} for a, b in options],
                    "correct_option_ids": correct},
        "explanation": explanation, "tags": [EK, tag],
    }


def fill(iid, stem, template, answer, cue, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "fill_blank", "difficulty": difficulty,
        "stem": stem,
        "payload": {"template": template,
                    "blanks": [{"id": "b1", "answer": answer, "cue": cue}]},
        "explanation": explanation, "tags": [EK, tag],
    }


def error_fix(iid, stem, sentence, wrong, correct, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "error_fix", "difficulty": difficulty,
        "stem": stem,
        "payload": {"sentence": sentence, "error_span": _span(iid, sentence, wrong),
                    "correct": correct},
        "explanation": explanation, "tags": [EK, tag],
    }


def build_sentence(iid, stem, pairs, answer_ids, zh, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "sentence_build", "difficulty": difficulty,
        "stem": stem,
        "payload": {"tokens": [{"id": a, "text": b} for a, b in pairs],
                    "answers": [answer_ids], "zh": zh},
        "explanation": explanation, "tags": [EK, tag],
    }


def transform(iid, stem, source, instruction, answers, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "transform", "difficulty": difficulty,
        "stem": stem,
        "payload": {"source": source, "instruction": instruction, "answers": answers},
        "explanation": explanation, "tags": [EK, tag],
    }


def translate(iid, stem, zh, answers, required, forbid, explanation, difficulty, tag):
    return {
        "id": iid, "point_id": POINT_ID, "type": "translate", "difficulty": difficulty,
        "stem": stem,
        "payload": {"zh": zh, "answers": answers,
                    "required_tokens": required, "forbid_tokens": forbid},
        "explanation": explanation, "tags": [EK, tag],
    }


def items() -> list[dict]:
    out: list[dict] = []

    # ---- drill 1：连词选择（8）----
    out.append(choice(
        "IT-AC-01", "选出正确的连词填空。", "I will call you ___ I arrive in Beijing.",
        [("a", "when"), ("b", "while"), ("c", "until"), ("d", "because")], ["a"],
        "指“到达的那一刻”，用 when；arrive 是瞬间动作，不用 while。", 1, "time"))
    out.append(choice(
        "IT-AC-02", "选出正确的连词填空。", "___ it rains tomorrow, we will stay at home.",
        [("a", "Although"), ("b", "If"), ("c", "Because"), ("d", "Until")], ["b"],
        "表示条件，用 If；注意从句用一般现在时 rains。", 1, "condition"))
    out.append(fill(
        "IT-AC-03", "填入合适的连词。",
        "He didn't go to bed {{b1}} he finished his homework.", "until", "not … until",
        "not … until 表示“直到……才”。", 2, "until"))
    out.append(choice(
        "IT-AC-04", "选出正确的连词填空。", "___ he is young, he knows a lot.",
        [("a", "Because"), ("b", "Although"), ("c", "Unless"), ("d", "So")], ["b"],
        "前后是让步关系，用 Although，且后面不能再加 but。", 2, "concession"))
    out.append(fill(
        "IT-AC-05", "填入合适的词完成结果状语从句。",
        "She was so tired {{b1}} she fell asleep at once.", "that", "so … that",
        "so + 形容词 + that 引导结果状语从句。", 2, "result"))
    out.append(choice(
        "IT-AC-06", "选出正确的词填空。", "It was ___ a hot day that we stayed indoors.",
        [("a", "so"), ("b", "such"), ("c", "very"), ("d", "too")], ["b"],
        "such + a + 形容词 + 名词 + that；so 后面不能直接跟名词短语。", 3, "result"))
    out.append(fill(
        "IT-AC-07", "填入合适的连词。",
        "We stayed at home {{b1}} it was raining hard.", "because", "表示原因",
        "表示原因用 because，且主句不能再加 so。", 1, "reason"))
    out.append(choice(
        "IT-AC-08", "选出正确的连词填空。", "I'll wait here ___ you come back.",
        [("a", "until"), ("b", "if"), ("c", "although"), ("d", "so")], ["a"],
        "“一直等到你回来”用 until。", 2, "until"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-AC-09", "句中有一处时态错误，改正它。", "I will call you when I will get home.",
        "will get", "get",
        "时间状语从句用一般现在时表将来（主将从现）。", 3, "main_future_sub_present"))
    out.append(error_fix(
        "IT-AC-10", "句中有一处时态错误，改正它。",
        "He has lived here since he has come to the city.",
        "has come", "came",
        "since 引导的时间状语从句用一般过去时。", 3, "since_clause"))
    out.append(error_fix(
        "IT-AC-11", "句中有一处时态错误，改正它。",
        "We will start as soon as the rain will stop.",
        "will stop", "stops",
        "as soon as 引导时间状语从句，用一般现在时表将来。", 3, "main_future_sub_present"))
    out.append(error_fix(
        "IT-AC-12", "句中有一处时态错误，改正它。",
        "As soon as I will arrive, I will call you.",
        "will arrive", "arrive",
        "主句已用将来时，时间状语从句改用一般现在时。", 3, "main_future_sub_present"))
    out.append(error_fix(
        "IT-AC-13", "句中有一处双重否定错误，改正它。",
        "Until you don't finish your homework, you can't watch TV.",
        "don't finish", "finish",
        "until 本身表示“直到”，从句不用否定；本句更自然的是 Not … until 结构。", 4, "until"))

    out.append(build_sentence(
        "IT-AC-14", "把词块排成一句通顺的英文。",
        [("t1", "call"), ("t2", "as soon as"), ("t3", "I"), ("t4", "will"),
         ("t5", "you"), ("t6", "arrive"), ("t7", "will arrive"), ("t8", "I")],
        ["t3", "t4", "t1", "t5", "t2", "t8", "t6"],
        "我一到就给你打电话。",
        "主句用 will call，as soon as 从句用 arrive；will arrive 是干扰项。", 3, "main_future_sub_present"))
    out.append(build_sentence(
        "IT-AC-15", "把词块排成一句通顺的英文。",
        [("t1", "tired"), ("t2", "kept"), ("t3", "Although"), ("t4", "he"),
         ("t5", "working"), ("t6", "was"), ("t7", "but"), ("t8", "he")],
        ["t3", "t4", "t6", "t1", "t8", "t2", "t5"],
        "虽然他很累，但他继续工作。",
        "Although 与 but 只能留一个，这里留 Although。", 3, "concession"))
    out.append(build_sentence(
        "IT-AC-16", "把词块排成一句通顺的英文。",
        [("t1", "heavy"), ("t2", "is"), ("t3", "The"), ("t4", "box"),
         ("t5", "so"), ("t6", "that"), ("t7", "can't"), ("t8", "I"),
         ("t9", "lift"), ("t10", "it")],
        ["t3", "t4", "t2", "t5", "t1", "t6", "t8", "t7", "t9", "t10"],
        "这个箱子太重了，我搬不动。",
        "so + 形容词 + that 引导结果状语从句。", 3, "result"))

    # ---- apply：合并与改写（6）----
    out.append(transform(
        "IT-AC-17", "把两句合并成含原因状语从句的一句。",
        "He didn't come. He was ill.", "用 because 合并",
        ["He didn't come because he was ill."],
        "原因从句用 because，主句不再加 so。", 3, "reason"))
    out.append(transform(
        "IT-AC-18", "把两句合并成含结果状语从句的一句。",
        "The box is very heavy. I can't carry it.", "用 so … that 合并",
        ["The box is so heavy that I can't carry it."],
        "very → so，后接 that 引导结果从句。", 3, "result"))
    out.append(fill(
        "IT-AC-19", "填入合适的连词。",
        "{{b1}} he is old, he works hard.", "Although", "表示让步",
        "让步关系用 Although，主句不加 but。", 3, "concession"))
    out.append(fill(
        "IT-AC-20", "填入合适的连词。",
        "I will wait here {{b1}} you come back.", "until", "表示“直到”",
        "until 引导时间状语从句。", 2, "until"))
    out.append(choice(
        "IT-AC-21", "选出正确的词填空。", "It was ___ fine weather that we went out.",
        [("a", "so"), ("b", "such"), ("c", "very"), ("d", "too")], ["b"],
        "weather 是不可数名词，用 such + 形容词 + 名词 + that。", 4, "result"))
    out.append(transform(
        "IT-AC-22", "用 unless 改写句子，句意不变。",
        "If you don't hurry, you will be late.", "用 unless 改写",
        ["Unless you hurry, you will be late."],
        "unless = if not，改写后从句要用肯定形式。", 4, "condition"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-AC-23", "选出正确的连词填空。", "He didn't go to bed ___ he finished the work.",
        [("a", "when"), ("b", "until"), ("c", "while"), ("d", "as soon as")], ["b"],
        "not … until 表示“直到……才”。", 4, "until"))
    out.append(choice(
        "IT-AC-24", "选出正确的连词填空。", "___ you work harder, you won't pass the exam.",
        [("a", "If"), ("b", "Unless"), ("c", "Although"), ("d", "Because")], ["b"],
        "unless = if not，与后面的 won't 呼应。", 4, "condition"))
    out.append(error_fix(
        "IT-AC-25", "句中有一处时态错误，改正它。",
        "We will go out if it will not rain tomorrow.",
        "will not rain", "doesn't rain",
        "条件状语从句用一般现在时表将来。", 5, "main_future_sub_present"))
    out.append(translate(
        "IT-AC-26", "翻译成英文，用时间状语从句。", "我一到北京就给你打电话。",
        ["I will call you as soon as I arrive in Beijing."],
        ["as soon as", "arrive"], ["will arrive"],
        "as soon as 从句用一般现在时 arrive。", 4, "main_future_sub_present"))
    out.append(translate(
        "IT-AC-27", "翻译成英文，用让步状语从句。", "虽然他很累，但他继续工作。",
        ["Although he was tired, he kept working."],
        ["Although", "kept"], ["but"],
        "Although 与 but 不能同时出现。", 4, "concession"))
    out.append(choice(
        "IT-AC-28", "选出正确的词填空。", "It is ___ an interesting book that I read it twice.",
        [("a", "so"), ("b", "such"), ("c", "very"), ("d", "too")], ["b"],
        "such + an + 形容词 + 名词 + that。", 5, "result"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-AC-1": ("teach", 1, "规则讲解：五类连词、主将从现、四个禁区", []),
        "L-AC-2": ("drill", 2, "连词选择：时间 / 条件 / 原因 / 让步 / 结果", ids[0:8]),
        "L-AC-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-AC-4": ("apply", 4, "句子合并、so…that、unless 改写", ids[16:22]),
        "L-AC-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-AC-2", "L-AC-3", "L-AC-4"], "min_stars": 1,
            }
        out.append(lv)
    return out


def build() -> dict:
    its = items()
    assert len(its) == 28, len(its)
    assert len({i["id"] for i in its}) == 28
    lvs = levels([i["id"] for i in its])
    point = {
        "id": POINT_ID,
        "code": "ADVERBIAL-CLAUSE",
        "title": "状语从句",
        "stage": "senior",
        "cefr": "B1",
        "grade": "八年级下—高一",
        "category": "clause",
        "summary": "时间/条件/原因/让步/结果状语从句，主将从现，because-so 与 although-but 不连用。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-adverbial-clause",
        "source_ref": "chapter-13",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ADVERBIAL-CLAUSE-LIVE",
            "title": "状语从句（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-adverbial-clause（chapter-13）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ADVERBIAL-CLAUSE", "title": "Unit 10 从句：状语从句", "order": 10,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.adverbial_clause.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
