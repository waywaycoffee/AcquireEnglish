"""生成「对等连接词与对等从句」语法点的完整 pack（1 点 / 5 关 / 28 题）。

覆盖初高中会考的：
1. 四个基本对等连接词 and / but / or / so，以及书面语里表原因的 for；
2. 关联连词 both…and / either…or / neither…nor / not only…but also 与“就近原则”；
3. 对等结构要同级（平行结构），并列句不能用逗号硬接（comma splice）。

    python3 build_coordinate_clause_pack.py --out ../pack.coordinate_clause.json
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

POINT_ID = "G-COORDINATE-CLAUSE"
EK = "error_kind:coordination"

TEACH_CARDS = [
    {
        "title": "四个基本连接词：and / but / or / so",
        "body_md": "对等连接词连接的是**地位相等**的两部分：词和词、短语和短语、句子和句子。\n\n"
        "- **and** 并列、递进：He is tall **and** strong.\n"
        "- **but** 转折：He is old **but** strong.\n"
        "- **or** 选择：Tea **or** coffee?\n"
        "- **so** 结果：It rained, **so** we stayed at home.\n\n"
        "书面语里还有一个表原因的 **for**（比 because 正式，且不能放句首）：\n"
        "- He must be out, **for** the light is off.\n\n"
        "**标点规则**：连接两个完整句子时，前面要有逗号；用逗号直接接两个句子（comma splice）是典型错误。\n"
        "- 错：~~He was tired, he went to bed early.~~\n"
        "- 对：He was tired, **so** he went to bed early. / He was tired**;** he went to bed early.",
        "examples": [
            {"en": "He is old but strong.", "zh": "他年纪大了，但很强壮。"},
            {"en": "It rained, so we stayed at home.", "zh": "下雨了，所以我们待在家里。"},
            {"en": "He must be out, for the light is off.", "zh": "他一定出去了，因为灯是关着的。"},
        ],
        "pitfall": "so 与 because、but 与 although 不能在同一句里同时出现。",
    },
    {
        "title": "关联连词：成对出现，还有“就近原则”",
        "body_md": "成对使用，前后结构必须对称：\n\n"
        "- **both … and …**：Both Tom **and** Jim **are** here.（谓语用复数）\n"
        "- **either … or …**：Either you **or** he **is** right.（就近）\n"
        "- **neither … nor …**：Neither he **nor** I **am** free.（就近）\n"
        "- **not only … but also …**：Not only he but also his parents **have** been there.（就近）\n"
        "- **not … but …**：He is **not** a teacher **but** a doctor.\n\n"
        "**就近原则**：either…or / neither…nor / not only…but also 连接主语时，谓语跟着**离它最近的那个主语**变。\n\n"
        "**not only 放句首**要部分倒装（Not only **can** he sing…），这条放到倒装那一关再练。",
        "examples": [
            {"en": "Both Tom and Jim are here.", "zh": "汤姆和吉姆都在。"},
            {"en": "Either you or he is right.", "zh": "不是你对，就是他对。"},
            {"en": "Not only he but also his parents have been to Beijing.", "zh": "不仅他，他父母也去过北京。"},
        ],
        "pitfall": "neither…nor 本身已是否定，不能再加 not：~~Neither he nor I am not free.~~",
    },
    {
        "title": "对等结构要同级：平行结构",
        "body_md": "连接词两边必须是**同一种语法成分**：\n\n"
        "- 名词配名词：I like **apples**, **oranges** and **bananas**.\n"
        "- 动名词配动名词：I like **singing** and **dancing**.（不是 ~~singing and to dance~~）\n"
        "- 形容词配形容词：She is **clever** and **hardworking**.\n"
        "- 句子配句子：**He opened the door** and **walked in**.（主语相同时可共用主语）\n\n"
        "三个以上并列时，前面用逗号，最后用 and/or 连接：A, B **and** C。\n\n"
        "**做选择题的抓手**：先看连接词两边“长得像不像”，不同类就是错的。",
        "examples": [
            {"en": "I like singing and dancing.", "zh": "我喜欢唱歌和跳舞。"},
            {"en": "She is clever and hardworking.", "zh": "她既聪明又勤奋。"},
            {"en": "He opened the door and walked in.", "zh": "他打开门走了进去。"},
        ],
        "pitfall": "把不定式、动名词、名词混着并列（to swim and running）是最常见的平行结构错误。",
    },
]


def _span(iid: str, sentence: str, wrong: str) -> list[int]:
    # 只有以字母开头/结尾才需要词边界；片段以逗号开头时前面紧挨字母，加了边界会搜不到。
    left = r"(?<![A-Za-z])" if wrong[0].isalpha() else ""
    right = r"(?![A-Za-z])" if wrong[-1].isalpha() else ""
    pattern = left + re.escape(wrong) + right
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

    # ---- drill 1：四个基本连接词与关联连词（8）----
    out.append(choice(
        "IT-CO-01", "选出正确的连接词。", "He is tall, ___ his brother is short.",
        [("a", "and"), ("b", "but"), ("c", "or"), ("d", "so")], ["b"],
        "前后意思相反，用 but。", 1, "basic_conj"))
    out.append(fill(
        "IT-CO-02", "填入一个连接词。",
        "Would you like tea {{b1}} coffee?", "or", "选择",
        "二选一用 or。", 1, "basic_conj"))
    out.append(choice(
        "IT-CO-03", "选出正确的连接词。", "It was raining, ___ we stayed at home.",
        [("a", "but"), ("b", "or"), ("c", "so"), ("d", "for")], ["c"],
        "前因后果，用 so。", 2, "basic_conj"))
    out.append(choice(
        "IT-CO-04", "选出正确的形式填空。", "___ my father ___ my mother are teachers.",
        [("a", "Both; and"), ("b", "Either; or"), ("c", "Neither; nor"),
         ("d", "Not only; but also")], ["a"],
        "谓语是 are，说明两个人都算，用 both…and。", 2, "correlative"))
    out.append(fill(
        "IT-CO-05", "填入与 neither 搭配的词。",
        "Neither Tom {{b1}} his friends were invited.", "nor", "neither…nor",
        "neither 与 nor 成对使用。", 2, "correlative"))
    out.append(choice(
        "IT-CO-06", "选出正确的形式填空。", "Not only he but also I ___ interested in it.",
        [("a", "is"), ("b", "am"), ("c", "are"), ("d", "be")], ["b"],
        "就近原则：离谓语最近的是 I，用 am。", 3, "proximity"))
    out.append(choice(
        "IT-CO-07", "选出正确的形式填空。", "Either you or he ___ to blame.",
        [("a", "are"), ("b", "is"), ("c", "am"), ("d", "be")], ["b"],
        "就近原则：he 是单数，用 is。", 3, "proximity"))
    out.append(choice(
        "IT-CO-08", "选出正确的连接词。", "He is not a teacher ___ a doctor.",
        [("a", "and"), ("b", "or"), ("c", "but"), ("d", "so")], ["c"],
        "not…but… 表示“不是……而是……”。", 2, "correlative"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-CO-09", "句中有一处主谓一致错误，改正它。",
        "Both Tom and his brother is good at maths.", "is", "are",
        "both…and 连接主语，谓语用复数。", 3, "correlative"))
    out.append(error_fix(
        "IT-CO-10", "句中有一处双重否定，改正它。",
        "Neither he nor I am not free today.", "am not", "am",
        "neither…nor 已含否定，不能再加 not。", 4, "correlative"))
    out.append(error_fix(
        "IT-CO-11", "句中有一处平行结构错误，改正它。",
        "I like apples, oranges and to eat bananas.", "to eat bananas", "bananas",
        "并列的应是三个名词，不能用不定式。", 4, "parallel"))
    out.append(error_fix(
        "IT-CO-12", "句中有一处标点/连接错误，改正它。",
        "He was tired, he went to bed early.", ", he went", ", so he went",
        "两个完整句子不能只用逗号连接，要加连接词 so。", 4, "comma_splice"))
    out.append(error_fix(
        "IT-CO-13", "句中有一处主谓一致错误，改正它。",
        "Either you or I are wrong.", "are", "am",
        "就近原则：I 对应 am。", 4, "proximity"))

    out.append(build_sentence(
        "IT-CO-14", "把词块排成一句通顺的英文。",
        [("t1", "is"), ("t2", "He"), ("t3", "both"), ("t4", "clever"),
         ("t5", "and"), ("t6", "hardworking"), ("t7", "but")],
        ["t2", "t1", "t3", "t4", "t5", "t6"],
        "他既聪明又勤奋。",
        "both…and… 连接两个形容词。", 2, "correlative"))
    out.append(build_sentence(
        "IT-CO-15", "把词块排成一句通顺的英文。",
        [("t1", "you"), ("t2", "Either"), ("t3", "or"), ("t4", "I"),
         ("t5", "am"), ("t6", "wrong"), ("t7", "are")],
        ["t2", "t1", "t3", "t4", "t5", "t6"],
        "不是你错了，就是我错了。",
        "either…or 就近原则，I 后接 am。", 3, "proximity"))
    out.append(build_sentence(
        "IT-CO-16", "把词块排成一句通顺的英文。",
        [("t1", "like"), ("t2", "I"), ("t3", "singing"), ("t4", "and"),
         ("t5", "dancing"), ("t6", "to dance")],
        ["t2", "t1", "t3", "t4", "t5"],
        "我喜欢唱歌和跳舞。",
        "平行结构：singing and dancing，不能混不定式。", 3, "parallel"))

    # ---- apply：合并、选择与翻译（6）----
    out.append(transform(
        "IT-CO-17", "用 neither…nor 合并成一句。",
        "He doesn't like tea. He doesn't like coffee.", "合并为一句",
        ["He likes neither tea nor coffee.",
         "He doesn't like either tea or coffee."],
        "neither…nor 表“两者都不”；也可用 not…either…or。", 4, "correlative"))
    out.append(transform(
        "IT-CO-18", "用 not only…but also 合并成一句。",
        "She can sing. She can also dance.", "合并为一句",
        ["She can not only sing but also dance.",
         "She not only can sing but also can dance."],
        "not only…but also 连接两个动词短语，注意结构对称。", 4, "correlative"))
    out.append(fill(
        "IT-CO-19", "填入一个词。",
        "{{b1}} Tom and Jim are good friends.", "Both", "两者都",
        "both…and 连接并列主语，谓语用复数。", 2, "correlative"))
    out.append(choice(
        "IT-CO-20", "选出正确的连接词。", "The room is small ___ comfortable.",
        [("a", "and"), ("b", "but"), ("c", "or"), ("d", "so")], ["b"],
        "small 与 comfortable 是转折关系。", 2, "basic_conj"))
    out.append(choice(
        "IT-CO-21", "选出正确的连接词。", "He must be ill, ___ he looks so pale.",
        [("a", "so"), ("b", "but"), ("c", "for"), ("d", "or")], ["c"],
        "for 在书面语里引出原因，且不能放句首。", 4, "basic_conj"))
    out.append(translate(
        "IT-CO-22", "翻译成英文。", "她既不喜欢咖啡也不喜欢茶。",
        ["She likes neither coffee nor tea.",
         "She doesn't like either coffee or tea."],
        ["neither", "nor"], ["not like neither"],
        "neither…nor 本身否定，不再加 not。", 4, "correlative"))

    # ---- boss：综合（6）----
    out.append(error_fix(
        "IT-CO-23", "句中有一处主谓一致错误，改正它。",
        "Neither of the answers are correct.", "are", "is",
        "neither of + 复数名词作主语，谓语用单数。", 5, "proximity"))
    out.append(choice(
        "IT-CO-24", "选出正确的形式填空。",
        "Not only he but also his parents ___ been to Beijing.",
        [("a", "has"), ("b", "have"), ("c", "is"), ("d", "was")], ["b"],
        "就近原则：parents 是复数，用 have。", 5, "proximity"))
    out.append(translate(
        "IT-CO-25", "翻译成英文。", "他不仅是我的老师，也是我的朋友。",
        ["He is not only my teacher but also my friend."],
        ["not only", "but also"], ["both", "and my friend"],
        "not only…but also 连接两个名词短语。", 4, "correlative"))
    out.append(fill(
        "IT-CO-26", "填入一个连接词。",
        "It was raining hard, {{b1}} we had to stay indoors.", "so", "结果",
        "前因后果用 so。", 2, "basic_conj"))
    out.append(choice(
        "IT-CO-27", "选出正确的连接词。", "Would you like to go now ___ later?",
        [("a", "and"), ("b", "or"), ("c", "but"), ("d", "so")], ["b"],
        "now 与 later 是选择关系。", 2, "basic_conj"))
    out.append(error_fix(
        "IT-CO-28", "句中有一处主谓一致错误，改正它。",
        "Neither Tom nor his friends is coming.", "is", "are",
        "就近原则：friends 是复数，用 are。", 5, "proximity"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-CO-1": ("teach", 1, "规则讲解：四个基本连接词、关联连词、平行结构", []),
        "L-CO-2": ("drill", 2, "基本连接词与关联连词", ids[0:8]),
        "L-CO-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-CO-4": ("apply", 4, "合并句子、就近原则与选择", ids[16:22]),
        "L-CO-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-CO-2", "L-CO-3", "L-CO-4"], "min_stars": 1,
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
        "code": "COORDINATION-AND-PARALLEL",
        "title": "对等连接词与对等从句",
        "stage": "senior",
        "cefr": "B1",
        "grade": "初三—高二",
        "category": "syntax",
        "summary": "and/but/or/so 与书面 for、关联连词与就近原则、平行结构与逗号拼接。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-coordinate-clause",
        "source_ref": "chapter-15",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-COORDINATE-LIVE",
            "title": "对等连接词与对等从句（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-coordinate-clause（chapter-15）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-COORDINATE", "title": "Unit 15 对等连接词与对等从句", "order": 15,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.coordinate_clause.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
