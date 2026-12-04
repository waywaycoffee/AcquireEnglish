"""生成「形容词从句简化」语法点的完整 pack（1 点 / 5 关 / 28 题）。

即定语从句（关系从句）的简化：
1. 删关系词与 be：who is standing → standing、which was built → built；
2. 主动 -ing / 被动 -ed；不能简化的情况（whose 等）；
3. 序数词、最高级、the only 后面的定语从句简化成 to do。

    python3 build_adjective_clause_reduction_pack.py --out ../pack.adjective_clause_reduction.json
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

POINT_ID = "G-ADJECTIVE-CLAUSE-REDUCTION"
EK = "error_kind:adj_clause_reduction"

TEACH_CARDS = [
    {
        "title": "定语从句怎么简化：删关系词 + 删 be",
        "body_md": "定语从句（关系从句）简化的固定套路：\n\n"
        "**第 1 步**：找到关系词 who / which / that；\n"
        "**第 2 步**：关系词后面如果是 **be 动词**，关系词和 be 一起删；\n"
        "**第 3 步**：留下的动词变成分词——主动 **-ing**，被动 **-ed**。\n\n"
        "例：\n"
        "- the man **who is standing** at the door → the man **standing** at the door\n"
        "- the book **which was written** by him → the book **written** by him\n"
        "- the girl **who sings** well → the girl **singing** well\n\n"
        "**简化后必须只剩分词短语**，不能再留 who / which / that：\n"
        "- 错：~~the man who standing at the door~~\n"
        "- 对：the man standing at the door",
        "examples": [
            {"en": "The man standing at the door is my uncle.", "zh": "站在门口的那个人是我叔叔。"},
            {"en": "The book written by him is popular.", "zh": "他写的那本书很受欢迎。"},
            {"en": "The girl singing on the stage is my sister.", "zh": "在台上唱歌的女孩是我妹妹。"},
        ],
        "pitfall": "把关系词留着、只把 be 删掉，是最常见的错法。",
    },
    {
        "title": "主动还是被动：看名词和动词谁对谁",
        "body_md": "判断标准只有一条：**被修饰的名词是动作的发出者，还是承受者？**\n\n"
        "- 发出者（主动）→ **-ing**：\n"
        "  the boy **playing** football（男孩踢球）\n"
        "  the people **living** next door（人们住隔壁）\n"
        "- 承受者（被动）→ **-ed**：\n"
        "  the car **made** in Japan（车被制造）\n"
        "  the problem **discussed** at the meeting（问题被讨论）\n\n"
        "**短的分词可以前置**，长的一般后置：\n"
        "- a **sleeping** baby（前置，习惯说法）\n"
        "- the students **sitting in the back row**（后置）\n\n"
        "**不能简化的情况**：关系词是 **whose** 时不能这样简化，因为简化后没法表达“谁的”：\n"
        "- the house **whose windows face south**（不能变成分词短语）",
        "examples": [
            {"en": "The people living next door are friendly.", "zh": "住在隔壁的人很友好。"},
            {"en": "The car made in Japan is expensive.", "zh": "日本制造的那辆车很贵。"},
            {"en": "The house whose windows face south is warm.", "zh": "窗户朝南的那栋房子很暖和。"},
        ],
        "pitfall": "别用 -ing 修饰“被……”的名词：~~the letter writing by Tom~~ 应为 written。",
    },
    {
        "title": "什么时候用不定式 to do",
        "body_md": "三类名词后面的定语从句，习惯上简化成 **to do**：\n\n"
        "1. **序数词**：the first / the second …\n"
        "   - He was the first man **to arrive**.\n"
        "2. **最高级**：the best / the only / the last\n"
        "   - She is the only person **to know** the answer.\n"
        "   - This is the best way **to solve** the problem.\n"
        "3. **不定代词 + 需要做的事**：\n"
        "   - I have something **to say**. / There is nothing **to worry** about.\n\n"
        "注意：这类 to do 表示“要去做 / 该做”，和 -ing（正在做）、-ed（被做）分工不同。\n"
        "- the man **to meet** you（要去见你的人）\n"
        "- the man **meeting** you（正在见你的人）\n"
        "- the man **met** by you（被你见到的人）",
        "examples": [
            {"en": "He was the first man to arrive.", "zh": "他是第一个到的人。"},
            {"en": "She is the only person to know the answer.", "zh": "她是唯一知道答案的人。"},
            {"en": "There is nothing to worry about.", "zh": "没有什么可担心的。"},
        ],
        "pitfall": "序数词后面不能写 -ing 或 -ed；the first arriving 是错的。",
    },
]


def _span(iid: str, sentence: str, wrong: str) -> list[int]:
    left = r"(?<![A-Za-z])" if wrong[0].isalpha() else ""
    right = r"(?![A-Za-z])" if wrong[-1].isalpha() else ""
    found = list(re.finditer(left + re.escape(wrong) + right, sentence))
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

    # ---- drill 1：删关系词、主被动（8）----
    out.append(choice(
        "IT-AR-01", "选出正确的形式填空。", "The man ___ at the door is my uncle.",
        [("a", "stands"), ("b", "standing"), ("c", "who standing"), ("d", "stood")], ["b"],
        "who is standing 简化成 standing。", 1, "active"))
    out.append(choice(
        "IT-AR-02", "选出正确的形式填空。", "The book ___ by him is very popular.",
        [("a", "writing"), ("b", "written"), ("c", "wrote"), ("d", "write")], ["b"],
        "书是“被写”，用过去分词 written。", 2, "passive"))
    out.append(fill(
        "IT-AR-03", "用括号里的词填空。",
        "The girl {{b1}} on the stage is my sister.", "singing", "who is singing",
        "女孩主动唱歌，用 -ing。", 2, "active"))
    out.append(fill(
        "IT-AR-04", "用括号里的词填空。",
        "The car {{b1}} in Japan is expensive.", "made", "which was made",
        "车是被制造的，用过去分词。", 2, "passive"))
    out.append(choice(
        "IT-AR-05", "选出正确的形式填空。", "Do you know the boy ___ football over there?",
        [("a", "played"), ("b", "playing"), ("c", "plays"), ("d", "to play")], ["b"],
        "男孩主动踢球，用 -ing。", 2, "active"))
    out.append(choice(
        "IT-AR-06", "选出正确的形式填空。", "He is the only person ___ the exam.",
        [("a", "passing"), ("b", "passed"), ("c", "to pass"), ("d", "pass")], ["c"],
        "the only 后面的定语从句简化成 to do。", 3, "infinitive"))
    out.append(fill(
        "IT-AR-07", "用括号里的词填空。",
        "There is nothing {{b1}} about.", "to worry", "不定式作定语",
        "nothing to worry about：不定式修饰不定代词。", 3, "infinitive"))
    out.append(choice(
        "IT-AR-08", "下面哪种关系词不能这样简化？", "选出不能简化成 -ing / -ed 的关系词。",
        [("a", "who"), ("b", "which"), ("c", "that"), ("d", "whose")], ["d"],
        "whose 表示“谁的”，简化成分词后无法表达所属关系。", 4, "boundary"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-AR-09", "句中有一处简化错误，改正它。",
        "The man who standing there is my father.", "who standing", "standing",
        "简化后不能再留 who。", 3, "leftover_relative"))
    out.append(error_fix(
        "IT-AR-10", "句中有一处分词形式错误，改正它。",
        "The letter writing by Tom was long.", "writing", "written",
        "信是被写的，用过去分词。", 3, "passive"))
    out.append(error_fix(
        "IT-AR-11", "句中有一处简化错误，改正它。",
        "The girl sings in the room is my sister.", "sings", "singing",
        "who sings → singing，不能保留谓语形式。", 3, "leftover_relative"))
    out.append(error_fix(
        "IT-AR-12", "句中有一处简化错误，改正它。",
        "This is the book which written by Lu Xun.", "which written", "written",
        "关系词和 be 要一起删，只删 be 是错的。", 4, "leftover_relative"))
    out.append(error_fix(
        "IT-AR-13", "句中有一处简化错误，改正它。",
        "The first man arrived was Tom.", "arrived", "to arrive",
        "序数词后用不定式。", 4, "infinitive"))

    out.append(build_sentence(
        "IT-AR-14", "把词块排成一句通顺的英文。",
        [("t1", "The"), ("t2", "student"), ("t3", "reading"), ("t4", "a"),
         ("t5", "book"), ("t6", "is"), ("t7", "my"), ("t8", "friend"),
         ("t9", "reads")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
        "正在读书的那个学生是我的朋友。",
        "who is reading → reading。", 3, "active"))
    out.append(build_sentence(
        "IT-AR-15", "把词块排成一句通顺的英文。",
        [("t1", "The"), ("t2", "book"), ("t3", "written"), ("t4", "by"),
         ("t5", "him"), ("t6", "is"), ("t7", "very"), ("t8", "popular"),
         ("t9", "writing")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
        "由他写的这本书很受欢迎。",
        "书是被写的，用 written。", 3, "passive"))
    out.append(build_sentence(
        "IT-AR-16", "把词块排成一句通顺的英文。",
        [("t1", "She"), ("t2", "is"), ("t3", "the"), ("t4", "only"),
         ("t5", "person"), ("t6", "to"), ("t7", "know"), ("t8", "the"),
         ("t9", "answer"), ("t10", "knowing")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
        "她是唯一知道答案的人。",
        "the only + 名词 + to do。", 4, "infinitive"))

    # ---- apply：整句改写（6）----
    out.append(transform(
        "IT-AR-17", "简化句中的定语从句。",
        "The boy who is playing basketball is my brother.", "删关系词与 be",
        ["The boy playing basketball is my brother."],
        "who is playing → playing。", 4, "active"))
    out.append(transform(
        "IT-AR-18", "简化句中的定语从句。",
        "The bridge which was built in 1990 is still in use.", "删关系词与 be",
        ["The bridge built in 1990 is still in use."],
        "which was built → built。", 4, "passive"))
    out.append(fill(
        "IT-AR-19", "用括号里的词填空。",
        "The people {{b1}} next door are very friendly.", "living", "who live",
        "people 主动住在隔壁，用 -ing。", 3, "active"))
    out.append(choice(
        "IT-AR-20", "选出正确的形式填空。", "The problem ___ at the meeting is important.",
        [("a", "discussing"), ("b", "discussed"), ("c", "discuss"), ("d", "to discuss")], ["b"],
        "问题是被讨论的，用过去分词。", 3, "passive"))
    out.append(choice(
        "IT-AR-21", "选出正确的形式填空。", "She is looking at a ___ baby.",
        [("a", "slept"), ("b", "sleeping"), ("c", "sleep"), ("d", "to sleep")], ["b"],
        "宝宝主动睡，用 -ing；短的分词可前置。", 2, "active"))
    out.append(translate(
        "IT-AR-22", "翻译成英文。", "被邀请参加聚会的客人都到了。",
        ["The guests invited to the party have all arrived."],
        ["invited"], ["inviting"],
        "客人是被邀请的，用过去分词 invited。", 4, "passive"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-AR-23", "选出正确的一句。", "下面哪一句是正确的？",
        [("a", "The man who standing there is my father."),
         ("b", "The man standing there is my father."),
         ("c", "The man stands there is my father."),
         ("d", "The man is standing there is my father.")], ["b"],
        "简化后不能保留 who，也不能保留谓语形式。", 4, "leftover_relative"))
    out.append(error_fix(
        "IT-AR-24", "句中有一处分词形式错误，改正它。",
        "The students studied in the classroom are from Class Two.",
        "studied", "studying",
        "学生主动学习，用 -ing。", 4, "active"))
    out.append(translate(
        "IT-AR-25", "翻译成英文。", "站在门口的那位女士是我的老师。",
        ["The woman standing at the door is my teacher."],
        ["standing"], ["who standing"],
        "who is standing → standing，且不留 who。", 4, "active"))
    out.append(fill(
        "IT-AR-26", "用括号里的词填空。",
        "This is the best way {{b1}} the problem.", "to solve", "最高级 + to do",
        "the best way to do sth。", 3, "infinitive"))
    out.append(choice(
        "IT-AR-27", "选出正确的形式填空。",
        "The languages ___ in Canada include English and French.",
        [("a", "speaking"), ("b", "spoken"), ("c", "speak"), ("d", "to speak")], ["b"],
        "语言是被说的，用过去分词。", 4, "passive"))
    out.append(error_fix(
        "IT-AR-28", "句中有一处简化错误，改正它。",
        "The girl danced on the stage is my cousin.", "danced", "dancing",
        "女孩主动跳舞，用 -ing。", 5, "active"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-AR-1": ("teach", 1, "规则讲解：删关系词与 be、主被动、to do 三情形", []),
        "L-AR-2": ("drill", 2, "关系词删除与主被动选择", ids[0:8]),
        "L-AR-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-AR-4": ("apply", 4, "整句改写与前置分词", ids[16:22]),
        "L-AR-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-AR-2", "L-AR-3", "L-AR-4"], "min_stars": 1,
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
        "code": "ADJECTIVE-CLAUSE-REDUCTION",
        "title": "形容词从句简化",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高一—高三",
        "category": "nonfinite",
        "summary": "删关系词与 be、who is doing → doing、which was done → done、序数词后用 to do。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-adjective-clause-reduction",
        "source_ref": "chapter-06",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ADJ-CLAUSE-REDUCTION-LIVE",
            "title": "形容词从句简化（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-adjective-clause-reduction（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ADJ-REDUCTION", "title": "Unit 17 从句简化：形容词从句", "order": 17,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out",
                    default=str(Path(__file__).with_name("pack.adjective_clause_reduction.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
