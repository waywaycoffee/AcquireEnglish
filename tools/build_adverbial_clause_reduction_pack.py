"""生成「副词从句简化」语法点的完整 pack（1 点 / 5 关 / 28 题）。

1. 时间从句 when / while / after / before / on + -ing；
2. 原因、条件、让步从句：because 删掉、although 可保留；
3. 悬垂分词：-ing 的逻辑主语必须是主句主语。

    python3 build_adverbial_clause_reduction_pack.py --out ../pack.adverbial_clause_reduction.json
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

POINT_ID = "G-ADVERBIAL-CLAUSE-REDUCTION"
EK = "error_kind:adv_clause_reduction"

TEACH_CARDS = [
    {
        "title": "时间从句：when / while / after / before",
        "body_md": "时间状语从句简化，**连接词保留还是删除**要看是哪一个：\n\n"
        "- **when / while** 可以保留：\n"
        "  **While cooking**, she heard a knock.\n"
        "  **When young**, he liked swimming.（be 省略）\n"
        "- **after / before** 通常删掉，靠 -ing / having done 表示先后：\n"
        "  **After finishing** the work, he went home.\n"
        "  **Before going** to bed, he read a book.\n"
        "- **on + -ing** 表示“一……就……”：\n"
        "  **On arriving** at the station, he called his mother.\n\n"
        "**注意主语一致**：简化后 -ing 的动作必须是主句主语做的。\n"
        "- 错：~~After finishing the work, the money was paid.~~\n"
        "- 对：After finishing the work, **he** was paid.",
        "examples": [
            {"en": "While cooking, she heard a knock.", "zh": "做饭时她听到敲门声。"},
            {"en": "After finishing the work, he went home.", "zh": "做完工作后他回家了。"},
            {"en": "On arriving at the station, he called his mother.", "zh": "一到车站他就给妈妈打了电话。"},
        ],
        "pitfall": "before / after 后面不能跟动词原形：~~Before go to bed~~ → Before going to bed。",
    },
    {
        "title": "原因、条件、让步：谁能保留，谁必须删",
        "body_md": "**原因从句**：because / since / as 简化后**要删掉**，只留 -ing：\n"
        "- Because he was ill → **Being ill**, he stayed at home.\n"
        "- 错：~~Because being ill, he stayed at home.~~\n\n"
        "**让步从句**：although / though **可以保留**，后面直接跟形容词或分词：\n"
        "- **Although tired**, he kept working.\n"
        "- **Though built** long ago, the bridge is still in use.\n\n"
        "**条件从句**有两个固定短语：\n"
        "- **If possible**, I will come tomorrow.\n"
        "- **If necessary**, call me at once.\n\n"
        "**被动关系**用 -ed：\n"
        "- **Built** in 1990, the school has a long history.（学校是被建的）",
        "examples": [
            {"en": "Being ill, he stayed at home.", "zh": "因为病了，他待在家里。"},
            {"en": "Although tired, he kept working.", "zh": "虽然累，他还是继续工作。"},
            {"en": "Built in 1990, the school has a long history.", "zh": "这所学校建于 1990 年，历史悠久。"},
        ],
        "pitfall": "because 和 although 的待遇相反：because 必须删，although 可以留。",
    },
    {
        "title": "悬垂分词：一句话就能查出来的错",
        "body_md": "简化后的 -ing / -ed 短语，**逻辑主语必须等于主句主语**：\n\n"
        "- ✔ **Walking** along the street, **I** met an old friend.（我走）\n"
        "- ✘ ~~**Walking** along the street, **a car** hit him.~~（车不会“走”）\n"
        "- ✘ ~~**Having finished** the work, **the money** was paid.~~（钱不会“完成工作”）\n\n"
        "**改法有两种**：\n"
        "1. 换主句主语：Walking along the street, **he** was hit by a car.\n"
        "2. 保留从句主语（独立主格）：**It being** rainy, the match was put off.\n\n"
        "**考试里的判断技巧**：读一遍“谁在做这个 -ing 动作”，说不通就是悬垂分词。",
        "examples": [
            {"en": "Walking along the street, I met an old friend.", "zh": "沿街走时我遇到一位老朋友。"},
            {"en": "Walking along the street, he was hit by a car.", "zh": "他沿街走时被车撞了。"},
            {"en": "It being rainy, the match was put off.", "zh": "因为下雨，比赛推迟了。"},
        ],
        "pitfall": "被动语态的主句很容易写出悬垂分词，因为“做事的人”常常没出现在主句里。",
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

    # ---- drill 1：时间与让步（8）----
    out.append(choice(
        "IT-ACR-01", "简化后应填入什么形式？", "___ the room, he found the window open.",
        [("a", "Entering"), ("b", "Entered"), ("c", "To enter"), ("d", "Enter")], ["a"],
        "he 主动走进，用 -ing。", 2, "active"))
    out.append(fill(
        "IT-ACR-02", "用括号里的词填空。",
        "After {{b1}} the work, he went home.", "finishing", "after + -ing",
        "after 后面接动名词。", 2, "time"))
    out.append(choice(
        "IT-ACR-03", "简化后应填入什么形式？", "___ in 1990, the school has trained many teachers.",
        [("a", "Building"), ("b", "Built"), ("c", "To build"), ("d", "Build")], ["b"],
        "学校是被建造的，用过去分词。", 3, "passive"))
    out.append(choice(
        "IT-ACR-04", "简化后应填入什么形式？", "While ___ in the kitchen, she heard a knock.",
        [("a", "cooked"), ("b", "cooking"), ("c", "cook"), ("d", "to cook")], ["b"],
        "she 主动做饭，用 -ing；while 可以保留。", 2, "time"))
    out.append(fill(
        "IT-ACR-05", "用括号里的词填空。",
        "{{b1}} ill, he didn't come to school.", "Being", "be 动词 → being",
        "because he was ill → Being ill。", 3, "reason"))
    out.append(choice(
        "IT-ACR-06", "简化后应填入什么形式？", "Although ___, he kept working.",
        [("a", "tired"), ("b", "tiring"), ("c", "tiredness"), ("d", "be tired")], ["a"],
        "although 可以保留，后面直接跟形容词。", 3, "concession"))
    out.append(fill(
        "IT-ACR-07", "用括号里的词填空。",
        "On {{b1}} at the station, he called his mother.", "arriving", "on + -ing",
        "on + -ing 表示“一……就……”。", 3, "time"))
    out.append(choice(
        "IT-ACR-08", "选出正确的形式填空。", "___ possible, I will come tomorrow.",
        [("a", "If"), ("b", "When"), ("c", "Though"), ("d", "Because")], ["a"],
        "If possible 是固定简化形式。", 3, "condition"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-ACR-09", "句中有一处分词形式错误，改正它。",
        "Entered the room, he found the window open.", "Entered", "Entering",
        "he 是主动走进，用 -ing。", 3, "active"))
    out.append(error_fix(
        "IT-ACR-10", "句中有一处动词形式错误，改正它。",
        "After finished the work, he went home.", "finished", "finishing",
        "after 后面接动名词。", 3, "time"))
    out.append(error_fix(
        "IT-ACR-11", "句中有一处分词形式错误，改正它。",
        "Building in 1990, the school has a long history.", "Building", "Built",
        "学校是被建造的，用过去分词。", 3, "passive"))
    out.append(error_fix(
        "IT-ACR-12", "句中有一处简化错误，改正它。",
        "Although he tired, he kept working.", "he tired", "tired",
        "although 后面的主语和 be 一起删掉。", 3, "concession"))
    out.append(error_fix(
        "IT-ACR-13", "句中有一处连接词多余，改正它。",
        "Because being ill, he stayed at home.", "Because being ill", "Being ill",
        "because 简化后要删掉，只留 -ing。", 4, "reason"))

    out.append(build_sentence(
        "IT-ACR-14", "把词块排成一句通顺的英文。",
        [("t1", "On"), ("t2", "arriving"), ("t3", "at"), ("t4", "the"),
         ("t5", "station"), ("t6", "he"), ("t7", "called"), ("t8", "his"),
         ("t9", "mother"), ("t10", "arrive")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
        "一到车站，他就给妈妈打了电话。",
        "on + -ing 表示“一……就……”。", 4, "time"))
    out.append(build_sentence(
        "IT-ACR-15", "把词块排成一句通顺的英文。",
        [("t1", "Being"), ("t2", "ill"), ("t3", "he"), ("t4", "didn't"),
         ("t5", "come"), ("t6", "to"), ("t7", "school"), ("t8", "Because")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
        "因为病了，他没来上学。",
        "because 要删掉；because he was ill → Being ill。", 3, "reason"))
    out.append(build_sentence(
        "IT-ACR-16", "把词块排成一句通顺的英文。",
        [("t1", "Although"), ("t2", "tired"), ("t3", "he"), ("t4", "kept"),
         ("t5", "working"), ("t6", "was"), ("t7", "being")],
        ["t1", "t2", "t3", "t4", "t5"],
        "虽然很累，他仍继续工作。",
        "although 保留，后面直接跟形容词。", 3, "concession"))

    # ---- apply：整句改写（6）----
    out.append(transform(
        "IT-ACR-17", "简化这个时间从句。",
        "When he saw the teacher, he stood up.", "改成 -ing 短语",
        ["Seeing the teacher, he stood up."],
        "when he saw → Seeing，时间关系由 -ing 承担。", 4, "active"))
    out.append(transform(
        "IT-ACR-18", "简化这个原因从句（注意否定）。",
        "Because she didn't know the way, she asked a policeman.", "改成 -ing 短语",
        ["Not knowing the way, she asked a policeman."],
        "否定分词：Not knowing。", 5, "negative"))
    out.append(fill(
        "IT-ACR-19", "用括号里的词填空。",
        "{{b1}} his homework, he went to bed.", "Having finished", "先完成",
        "先完成作业再睡觉，用 having done。", 3, "perfect"))
    out.append(choice(
        "IT-ACR-20", "简化后应填入什么形式？", "___ from the hill, the village looks beautiful.",
        [("a", "Seen"), ("b", "Seeing"), ("c", "See"), ("d", "To see")], ["a"],
        "村庄是被看的，用 Seen。", 3, "passive"))
    out.append(choice(
        "IT-ACR-21", "选出正确的形式填空。", "___ reading the letter, she smiled.",
        [("a", "While"), ("b", "During"), ("c", "For"), ("d", "Since")], ["a"],
        "while + -ing 表示“在读信的时候”；during 是介词，后面不能直接接 -ing 短语。", 4, "time"))
    out.append(translate(
        "IT-ACR-22", "翻译成英文，用 -ing 短语开头。", "听到这个消息，他们都跳了起来。",
        ["Hearing the news, they all jumped up."],
        ["Hearing"], ["Heard"],
        "they 主动听到，用 Hearing。", 4, "active"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-ACR-23", "下面哪一句的简化是错的？", "选出错误的一句。",
        [("a", "While cooking, she heard a knock."),
         ("b", "Built in 1990, the school is old."),
         ("c", "Entered the room, he found the window open."),
         ("d", "Having finished the work, he went home.")], ["c"],
        "走进房间的是 he（主动），要用 Entering。", 5, "dangling"))
    out.append(error_fix(
        "IT-ACR-24", "句中有一处悬垂分词，改正它。",
        "Walking along the street, a car hit him.", "a car hit him", "he was hit by a car",
        "走路的只能是 he，主句主语要能接住 Walking。", 5, "dangling"))
    out.append(translate(
        "IT-ACR-25", "翻译成英文，用 having done 开头。", "写完作业后，他去睡觉了。",
        ["Having finished his homework, he went to bed."],
        ["Having finished"], ["Finished his homework"],
        "先写完再睡觉，用 Having finished。", 4, "perfect"))
    out.append(fill(
        "IT-ACR-26", "用括号里的词填空。",
        "{{b1}} hard, you will succeed.", "Working", "条件简化",
        "If you work hard → Working hard。", 3, "condition"))
    out.append(choice(
        "IT-ACR-27", "选出正确的形式填空。", "___ he was tired, he kept working.",
        [("a", "Although"), ("b", "However"), ("c", "Because"), ("d", "So")], ["a"],
        "让步从句用 Although 引导。", 3, "concession"))
    out.append(error_fix(
        "IT-ACR-28", "句中有一处动词形式错误，改正它。",
        "Before go to bed, he read a book.", "go", "going",
        "before 后面接动名词。", 3, "time"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-ACR-1": ("teach", 1, "规则讲解：时间从句、原因与让步、悬垂分词", []),
        "L-ACR-2": ("drill", 2, "时间与让步从句简化选择", ids[0:8]),
        "L-ACR-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-ACR-4": ("apply", 4, "整句改写与 on + -ing", ids[16:22]),
        "L-ACR-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-ACR-2", "L-ACR-3", "L-ACR-4"], "min_stars": 1,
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
        "code": "ADVERBIAL-CLAUSE-REDUCTION",
        "title": "副词从句简化",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高一—高三",
        "category": "nonfinite",
        "summary": "while/after/before/on + -ing、because 删连接词、although 可保留、悬垂分词。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-adverbial-clause-reduction",
        "source_ref": "chapter-06",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ADV-CLAUSE-REDUCTION-LIVE",
            "title": "副词从句简化（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-adverbial-clause-reduction（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ADV-REDUCTION", "title": "Unit 19 从句简化：副词从句", "order": 19,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out",
                    default=str(Path(__file__).with_name("pack.adverbial_clause_reduction.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
