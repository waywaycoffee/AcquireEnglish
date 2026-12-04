"""生成「定语从句（关系从句）」语法点的完整 pack（1 点 / 5 关 / 28 题）。

分工：和 G-NOUN-CLAUSE 正好成对——名词从句里 that 不作成分，定语从句里关系词必须作成分。
考点集中在：关系代词 who/whom/which/that/whose、关系副词 where/when/why、
限制性 vs 非限制性（逗号后不能用 that）、以及「介词 + which/whom」。

    python3 build_relative_clause_pack.py --out ../pack.relative_clause.live.json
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

POINT_ID = "G-RELATIVE-CLAUSE"
EK = "error_kind:relative_clause"

TEACH_CARDS = [
    {
        "title": "关系词必须在从句里当成分",
        "body_md": "定语从句 = 先行词 + 关系词 + 从句。判断只做一件事：**把先行词代回从句，看缺什么成分**。\n\n"
        "| 从句缺的成分 | 用哪个关系词 |\n|---|---|\n"
        "| 缺主语（指人） | who / that |\n"
        "| 缺宾语（指人） | whom / who / that（可省） |\n"
        "| 缺主语或宾语（指物） | which / that（作宾语可省） |\n"
        "| 缺定语（“……的”） | whose |\n\n"
        "从句**不缺主宾**、只缺时间/地点/原因状语时，才用关系副词：\n\n"
        "- the day **when** we met / the house **where** we lived / the reason **why** he was late",
        "examples": [
            {"en": "The man who is talking to my father is our teacher.", "zh": "和我父亲说话的那个人是我们的老师。"},
            {"en": "This is the house where we lived last year.", "zh": "这就是我们去年住过的房子。"},
            {"en": "The girl whose hair is long is my cousin.", "zh": "那个长头发的女孩是我表妹。"},
        ],
        "pitfall": "判断 where 还是 which：从句里 lived 后面没有 in，就说明 in 已经由 where 承担，用 where；若写了 lived in，就用 which/that。",
    },
    {
        "title": "限制性 vs 非限制性：逗号一加，that 就出局",
        "body_md": "两种写法意思不同：\n\n"
        "- **限制性**（无逗号）：删掉从句，句子意思就变了\n"
        "  The students **who passed the exam** got prizes.（只有通过的那部分学生）\n"
        "- **非限制性**（有逗号）：从句只是补充说明，删掉不影响主干\n"
        "  My brother, **who is a doctor**, lives in Beijing.\n\n"
        "三条硬规则：\n\n"
        "1. 逗号后**不能用 that**，指人用 who，指物用 which；\n"
        "2. 逗号后**关系词不能省略**；\n"
        "3. 非限制性从句不能修饰整个句子的“唯一”对象时随意加逗号（My only brother, who… 会显得还有别的兄弟）。",
        "examples": [
            {"en": "My brother, who is a doctor, lives in Beijing.", "zh": "我哥哥是医生，他住在北京。"},
            {"en": "The students who passed the exam got prizes.", "zh": "通过考试的学生得到了奖品。"},
            {"en": "The book, which I bought last week, is very useful.", "zh": "我上周买的那本书很有用。"},
        ],
        "pitfall": "写着逗号还用 that，是这一章最高频的扣分点。",
    },
    {
        "title": "只有 that / 不能用 that 的清单",
        "body_md": "**只能用 that**（不能用 which/who）：\n\n"
        "- 先行词是 all / everything / anything / nothing / little / much\n"
        "- 先行词被序数词、最高级、the only、the very 修饰\n"
        "- 先行词既有人又有物\n\n"
        "**不能用 that**：\n\n"
        "- 逗号后的非限制性从句\n"
        "- 介词后面（in which / with whom，不能说 in that）\n\n"
        "另外两个高频结构：\n\n"
        "- **the reason why he was late**（why 作原因状语）vs **the reason that he gave**（gave 缺宾语，用 that/which）\n"
        "- **the way (that/in which) he speaks**，the way 后面不用 how",
        "examples": [
            {"en": "This is the best film that I have ever seen.", "zh": "这是我看过的最好的电影。"},
            {"en": "Everything that he said is true.", "zh": "他说的一切都是真的。"},
            {"en": "This is the pen with which I wrote the letter.", "zh": "这就是我用来写那封信的笔。"},
        ],
        "pitfall": "the way how 是错的；the reason why 和 the reason that 取决于从句缺不缺宾语。",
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

    # ---- drill 1：关系词选择（8）----
    out.append(choice(
        "IT-RC-01", "选出正确的关系词填空。", "The man ___ is talking to my father is our teacher.",
        [("a", "who"), ("b", "which"), ("c", "whose"), ("d", "where")], ["a"],
        "先行词 the man 指人，从句缺主语，用 who。", 1, "relative_pronoun"))
    out.append(choice(
        "IT-RC-02", "选出正确的关系词填空。", "The book, ___ is very interesting, was written by him.",
        [("a", "that"), ("b", "which"), ("c", "who"), ("d", "what")], ["b"],
        "逗号后的非限制性从句不能用 that，指物用 which。", 3, "non_restrictive"))
    out.append(fill(
        "IT-RC-03", "用正确的关系词填空。",
        "The girl {{b1}} hair is long is my cousin.", "whose", "表示“……的”",
        "从句缺定语，用 whose。", 2, "whose"))
    out.append(choice(
        "IT-RC-04", "选出正确的关系词填空。", "This is the house ___ we lived last year.",
        [("a", "which"), ("b", "that"), ("c", "where"), ("d", "who")], ["c"],
        "lived 后面没有介词 in，缺地点状语，用 where。", 3, "relative_adverb"))
    out.append(fill(
        "IT-RC-05", "用正确的关系词填空。",
        "I still remember the day {{b1}} we first met.", "when", "表示时间",
        "从句缺时间状语，用 when。", 2, "relative_adverb"))
    out.append(choice(
        "IT-RC-06", "选出正确的关系词填空。", "Everything ___ he said is true.",
        [("a", "which"), ("b", "that"), ("c", "what"), ("d", "who")], ["b"],
        "先行词是 everything 时只能用 that。", 2, "that_only"))
    out.append(choice(
        "IT-RC-07", "选出正确的关系词填空。", "He is the only person ___ can help you.",
        [("a", "which"), ("b", "who"), ("c", "that"), ("d", "whose")], ["c"],
        "先行词被 the only 修饰时只能用 that。", 3, "that_only"))
    out.append(fill(
        "IT-RC-08", "用正确的关系词填空。",
        "This is the reason {{b1}} he was late.", "why", "表示原因",
        "从句 he was late 成分完整，缺原因状语，用 why。", 3, "relative_adverb"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-RC-09", "句中有一处关系词错误，改正它。",
        "The man who he is standing there is my uncle.",
        "who he", "who",
        "关系词 who 本身作从句主语，后面不能再加 he。", 3, "double_subject"))
    out.append(error_fix(
        "IT-RC-10", "句中有一处关系词错误，改正它。",
        "This is the book who I bought yesterday.",
        "who", "which",
        "先行词 the book 指物，用 which。", 2, "relative_pronoun"))
    out.append(error_fix(
        "IT-RC-11", "句中有一处关系词错误，改正它。",
        "The house which we lived last year is old.",
        "which", "where",
        "lived 后没有 in，缺地点状语，用 where。", 3, "relative_adverb"))
    out.append(error_fix(
        "IT-RC-12", "句中有一处关系词错误，改正它。",
        "I know a girl which father is a doctor.",
        "which", "whose",
        "从句缺定语“……的”，用 whose。", 3, "whose"))
    out.append(error_fix(
        "IT-RC-13", "句中有一处关系词错误，改正它。",
        "The film, that I saw last night, was boring.",
        "that", "which",
        "逗号后的非限制性从句不能用 that，改 which。", 3, "non_restrictive"))

    out.append(build_sentence(
        "IT-RC-14", "把词块排成一句通顺的英文。",
        [("t1", "who"), ("t2", "is"), ("t3", "The"), ("t4", "man"),
         ("t5", "standing"), ("t6", "my"), ("t7", "uncle"), ("t8", "which")],
        ["t3", "t4", "t1", "t2", "t5", "t6", "t7"],
        "站在那里的那个人是我叔叔。",
        "who 作从句主语，which 是干扰项。", 2, "relative_pronoun"))
    out.append(build_sentence(
        "IT-RC-15", "把词块排成一句通顺的英文。",
        [("t1", "book"), ("t2", "I"), ("t3", "This"), ("t4", "that"),
         ("t5", "bought"), ("t6", "is"), ("t7", "yesterday"), ("t8", "who")],
        ["t3", "t6", "t1", "t4", "t2", "t5", "t7"],
        "这就是我昨天买的那本书。",
        "先行词 book 指物，关系代词用 that。", 3, "relative_pronoun"))
    out.append(build_sentence(
        "IT-RC-16", "把词块排成一句通顺的英文。",
        [("t1", "hair"), ("t2", "The"), ("t3", "girl"), ("t4", "whose"),
         ("t5", "long"), ("t6", "is"), ("t7", "my"), ("t8", "cousin")],
        ["t2", "t3", "t4", "t1", "t6", "t5", "t7", "t8"],
        "那个长头发的女孩是我表妹。",
        "whose hair 作从句主语的一部分。", 3, "whose"))

    # ---- apply：合并、介词+关系代词、非限制性（6）----
    out.append(transform(
        "IT-RC-17", "把两句合并成含定语从句的一句。",
        "I met a boy. He can speak French.", "用 who 合并",
        ["I met a boy who can speak French."],
        "He 指人作主语，用 who 连接。", 3, "combine"))
    out.append(transform(
        "IT-RC-18", "把两句合并成含定语从句的一句。",
        "I know a girl. Her father is a doctor.", "用 whose 合并",
        ["I know a girl whose father is a doctor."],
        "Her father → whose father，whose 作定语。", 3, "whose"))
    out.append(fill(
        "IT-RC-19", "填入正确的介词（与 which 搭配）。",
        "This is the pen {{b1}} which I wrote the letter.", "with", "write with a pen",
        "write with a pen，介词 with 提到 which 前。", 4, "prep_which"))
    out.append(fill(
        "IT-RC-20", "用正确的关系词填空。",
        "I'll never forget the day {{b1}} I joined the army.", "when", "表示时间",
        "从句成分完整，缺时间状语，用 when。", 3, "relative_adverb"))
    out.append(choice(
        "IT-RC-21", "选出正确的关系词填空。", "My brother, ___ is a doctor, lives in Beijing.",
        [("a", "that"), ("b", "who"), ("c", "which"), ("d", "whose")], ["b"],
        "逗号后的非限制性从句指人用 who，不能用 that。", 4, "non_restrictive"))
    out.append(transform(
        "IT-RC-22", "把关系代词改成“介词 + which”。",
        "The house which we live in is old.", "改写成 in which 结构",
        ["The house in which we live is old."],
        "live in the house → the house in which we live。", 4, "prep_which"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-RC-23", "选出正确的关系词填空。", "This is the best film ___ I have ever seen.",
        [("a", "which"), ("b", "that"), ("c", "what"), ("d", "who")], ["b"],
        "先行词被最高级修饰时只能用 that。", 4, "that_only"))
    out.append(choice(
        "IT-RC-24", "选出正确的关系词填空。", "There is nothing ___ can stop him.",
        [("a", "which"), ("b", "what"), ("c", "that"), ("d", "who")], ["c"],
        "先行词是 nothing 时只能用 that。", 4, "that_only"))
    out.append(error_fix(
        "IT-RC-25", "句中有一处关系词错误，改正它。",
        "The man which is talking to my father is our teacher.",
        "which", "who",
        "先行词 the man 指人，作从句主语用 who。", 5, "relative_pronoun"))
    out.append(translate(
        "IT-RC-26", "翻译成英文，用定语从句。", "我昨天买的那本书很有趣。",
        ["The book that I bought yesterday is very interesting."],
        ["that", "bought"], ["who"],
        "先行词 book 指物，作 bought 的宾语，用 that/which。", 4, "combine"))
    out.append(translate(
        "IT-RC-27", "翻译成英文，用定语从句。", "这就是我们去年住过的房子。",
        ["This is the house where we lived last year."],
        ["where"], ["which we lived in"],
        "live 后无介词，缺地点状语，用 where。", 4, "relative_adverb"))
    out.append(choice(
        "IT-RC-28", "选出正确的关系词填空。", "The reason ___ he gave was not true.",
        [("a", "why"), ("b", "that"), ("c", "where"), ("d", "when")], ["b"],
        "gave 缺宾语，从句缺宾语用 that/which；why 只在从句成分完整时用。", 5, "why_vs_that"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-RC-1": ("teach", 1, "规则讲解：关系词作成分、限制性/非限制性、that 清单", []),
        "L-RC-2": ("drill", 2, "关系词选择：who / which / whose / where / when", ids[0:8]),
        "L-RC-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-RC-4": ("apply", 4, "句子合并、介词 + which、非限制性", ids[16:22]),
        "L-RC-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-RC-2", "L-RC-3", "L-RC-4"], "min_stars": 1,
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
        "code": "RELATIVE-CLAUSE",
        "title": "定语从句",
        "stage": "senior",
        "cefr": "B1",
        "grade": "九年级—高一",
        "category": "clause",
        "summary": "关系代词与关系副词的选择、限制性/非限制性、that 的使用清单、介词 + which。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-relative-clause",
        "source_ref": "chapter-14",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-RELATIVE-CLAUSE-LIVE",
            "title": "定语从句（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-relative-clause（chapter-14）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-RELATIVE-CLAUSE", "title": "Unit 9 从句：定语从句", "order": 9,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.relative_clause.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
