"""生成「介词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

覆盖初高中会考的：
1. 空间介词：in / on / at / under / over / above / between / among / through / across；
2. 时间介词：in / on / at 的分工，for / since / during / by / until；
3. 介词短语与固定搭配：介词后接 V-ing、look forward to doing、be used to doing、because of / despite。

    python3 build_preposition_pack.py --out ../pack.preposition.json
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

POINT_ID = "G-PREPOSITION"
EK = "error_kind:preposition"

TEACH_CARDS = [
    {
        "title": "空间介词：点、面、体，还有“穿过”和“越过”",
        "body_md": "把空间想成三种维度，介词就分得清：\n\n"
        "- **at** 一个点：at the door、at the bus stop\n"
        "- **on** 一个面（接触）：on the desk、on the wall、on the ceiling\n"
        "- **in** 一个体（包围）：in the box、in the room、in the water\n\n"
        "**上下前后**\n"
        "- under 正下方 / below 低于（不一定正下）/ over 正上方、覆盖 / above 高于\n"
        "- in front of 前面 / behind 后面 / beside、next to 旁边 / between 两者之间 / among 三者以上\n\n"
        "**穿过类**\n"
        "- **through** 从内部穿过：through the tunnel、through the forest\n"
        "- **across** 从表面横过：across the street、across the river（桥）\n"
        "- **over** 越过上方：jump over the wall",
        "examples": [
            {"en": "The book is on the desk.", "zh": "书在桌上。"},
            {"en": "The train went through the tunnel.", "zh": "火车穿过隧道。"},
            {"en": "He sat between his two friends.", "zh": "他坐在两个朋友中间。"},
        ],
        "pitfall": "on 是接触表面，over 是悬在上方；between 只能用于两者，三者以上用 among。",
    },
    {
        "title": "时间介词：in 大、on 具体、at 精确",
        "body_md": "**1. in / on / at**\n"
        "- **in** + 年、月、季节、上午/下午/晚上：in 2024、in May、in summer、in the morning\n"
        "- **on** + 具体某天、某天的上下午：on Monday、on May 5th、on Monday morning、on a cold winter morning\n"
        "- **at** + 钟点、night、noon、weekend（英式 at the weekend）：at six、at night、at noon\n\n"
        "**2. for / since / during**\n"
        "- **for + 一段时间**：for two hours、for three years\n"
        "- **since + 时间点**：since 2010、since last week\n"
        "- **during + 名词**：during the holiday\n\n"
        "**3. by / until**\n"
        "- **by** 到……之前（完成）：Finish it **by** Friday.\n"
        "- **until** 直到……（持续）：I waited **until** six.",
        "examples": [
            {"en": "He was born on May 5th.", "zh": "他出生于 5 月 5 日。"},
            {"en": "She has lived here since 2010.", "zh": "她从 2010 年起就住在这里。"},
            {"en": "Please finish the report by Friday.", "zh": "请在周五前完成报告。"},
        ],
        "pitfall": "“在周一早上”是 on Monday morning，不是 in；since 后面跟时间点，for 后面跟时间段。",
    },
    {
        "title": "介词后面只能跟名词性的东西",
        "body_md": "介词是“带名词的”，后面接：名词 / 代词宾格 / 动名词（V-ing）/ 名词性从句。\n\n"
        "- 动词作宾语要变 **-ing**：He is good at **swimming**. / I'm looking forward to **seeing** you.\n"
        "- 代词用宾格：between you and **me**、with **him**。\n\n"
        "**三个高频陷阱搭配**\n"
        "1. **look forward to doing**：这里的 to 是介词，不是不定式符号。\n"
        "2. **be used to doing**（习惯于）≠ used to do（过去常常）。\n"
        "3. **because of / despite / in spite of** 后面只能跟名词或 V-ing，不能跟句子：\n"
        "   - Because of the rain, we stayed at home. ✔\n"
        "   - ~~Despite of the rain~~ ✘（despite 后面不加 of）",
        "examples": [
            {"en": "I'm looking forward to hearing from you.", "zh": "期待收到你的来信。"},
            {"en": "He is used to getting up early.", "zh": "他习惯了早起。"},
            {"en": "Because of the rain, we stayed at home.", "zh": "因为下雨，我们待在家里。"},
        ],
        "pitfall": "to 在 look forward to / be used to / pay attention to 里都是介词，后面必须接 V-ing。",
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

    # ---- drill 1：空间与时间（8）----
    out.append(choice(
        "IT-PP-01", "选出正确的介词。", "The book is ___ the desk.",
        [("a", "in"), ("b", "on"), ("c", "at"), ("d", "under")], ["b"],
        "书和桌面接触，用 on。", 1, "space"))
    out.append(choice(
        "IT-PP-02", "选出正确的介词。", "We arrived ___ Beijing at six.",
        [("a", "at"), ("b", "to"), ("c", "in"), ("d", "on")], ["c"],
        "到达大城市用 arrive in，到达小地点用 arrive at。", 2, "space"))
    out.append(fill(
        "IT-PP-03", "填入一个介词。",
        "The cat is hiding {{b1}} the table.", "under", "正下方",
        "猫在桌子正下方，用 under。", 1, "space"))
    out.append(choice(
        "IT-PP-04", "选出正确的介词。", "He was born ___ May 5th.",
        [("a", "in"), ("b", "at"), ("c", "on"), ("d", "for")], ["c"],
        "具体到某一天用 on。", 2, "time"))
    out.append(fill(
        "IT-PP-05", "填入一个介词。",
        "I get up at six {{b1}} the morning.", "in", "in the morning",
        "固定搭配 in the morning。", 2, "time"))
    out.append(choice(
        "IT-PP-06", "选出正确的介词。", "She has lived here ___ 2010.",
        [("a", "for"), ("b", "since"), ("c", "in"), ("d", "from")], ["b"],
        "since + 时间点，for + 时间段。", 2, "time"))
    out.append(choice(
        "IT-PP-07", "选出正确的介词。", "I have waited ___ two hours.",
        [("a", "since"), ("b", "for"), ("c", "during"), ("d", "by")], ["b"],
        "two hours 是一段时间，用 for。", 1, "time"))
    out.append(choice(
        "IT-PP-08", "选出正确的介词。", "He sat ___ his two friends.",
        [("a", "among"), ("b", "between"), ("c", "in"), ("d", "through")], ["b"],
        "两者之间用 between，三者以上用 among。", 2, "space"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-PP-09", "句中有一处介词错误，改正它。",
        "He is good in English.", "in", "at",
        "be good at 是固定搭配。", 2, "collocation"))
    out.append(error_fix(
        "IT-PP-10", "句中有一处动词形式错误，改正它。",
        "I am looking forward to see you.", "see", "seeing",
        "look forward to 的 to 是介词，后面接 V-ing。", 3, "gerund_after_prep"))
    out.append(error_fix(
        "IT-PP-11", "句中有一处介词多余，改正它。",
        "Despite of the rain, we went out.", "Despite of", "Despite",
        "despite 后面不加 of；in spite of 才带 of。", 4, "concession"))
    out.append(error_fix(
        "IT-PP-12", "句中有一处时间介词错误，改正它。",
        "He has worked here for 2019.", "for", "since",
        "2019 是时间点，要用 since。", 3, "time"))
    out.append(error_fix(
        "IT-PP-13", "句中有一处时间介词错误，改正它。",
        "In Monday morning, we have a meeting.", "In", "On",
        "具体某天的上午用 on Monday morning。", 3, "time"))

    out.append(build_sentence(
        "IT-PP-14", "把词块排成一句通顺的英文。",
        [("t1", "look"), ("t2", "I"), ("t3", "forward"), ("t4", "to"),
         ("t5", "hearing"), ("t6", "from"), ("t7", "you"), ("t8", "hear")],
        ["t2", "t1", "t3", "t4", "t5", "t6", "t7"],
        "我期待收到你的来信。",
        "look forward to 后面接 V-ing；hear 是干扰项。", 3, "gerund_after_prep"))
    out.append(build_sentence(
        "IT-PP-15", "把词块排成一句通顺的英文。",
        [("t1", "The"), ("t2", "meeting"), ("t3", "begins"), ("t4", "at"),
         ("t5", "two"), ("t6", "o'clock"), ("t7", "in")],
        ["t1", "t2", "t3", "t4", "t5", "t6"],
        "会议两点开始。",
        "具体钟点用 at。", 2, "time"))
    out.append(build_sentence(
        "IT-PP-16", "把词块排成一句通顺的英文。",
        [("t1", "There"), ("t2", "are"), ("t3", "some"), ("t4", "books"),
         ("t5", "on"), ("t6", "the"), ("t7", "table"), ("t8", "in")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
        "桌子上有一些书。",
        "书在桌面（表面接触）用 on。", 2, "space"))

    # ---- apply：短语互换与搭配（6）----
    out.append(transform(
        "IT-PP-17", "用 because of 改写句子。",
        "Because it rained, we stayed at home.", "改成 because of + 名词",
        ["Because of the rain, we stayed at home."],
        "because 后面跟句子，because of 后面只能跟名词或 V-ing。", 4, "reason"))
    out.append(fill(
        "IT-PP-18", "填入一个介词。",
        "He is interested {{b1}} science.", "in", "be interested in",
        "be interested in 是固定搭配。", 3, "collocation"))
    out.append(choice(
        "IT-PP-19", "选出正确的介词。", "The train went ___ the tunnel.",
        [("a", "across"), ("b", "through"), ("c", "over"), ("d", "above")], ["b"],
        "从隧道内部穿过用 through；across 是表面横过。", 3, "space"))
    out.append(choice(
        "IT-PP-20", "选出正确的介词。", "There is a bridge ___ the river.",
        [("a", "on"), ("b", "in"), ("c", "over"), ("d", "through")], ["c"],
        "桥在河的正上方跨过，用 over。", 3, "space"))
    out.append(translate(
        "IT-PP-21", "翻译成英文。", "我同意你的看法。",
        ["I agree with you."],
        ["agree with"], ["agree to you"],
        "同意某人用 agree with；同意计划用 agree to。", 3, "collocation"))
    out.append(translate(
        "IT-PP-22", "翻译成英文。", "他擅长游泳。",
        ["He is good at swimming."],
        ["good at swimming"], ["good in swimming"],
        "be good at + V-ing。", 3, "gerund_after_prep"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-PP-23", "选出正确的介词。", "She is afraid ___ spiders.",
        [("a", "at"), ("b", "of"), ("c", "with"), ("d", "for")], ["b"],
        "be afraid of 是固定搭配。", 2, "collocation"))
    out.append(error_fix(
        "IT-PP-24", "句中有一处时间介词错误，改正它。",
        "Please finish the work until Friday.", "until", "by",
        "by 表示“到……之前完成”，until 表示“一直持续到”。", 5, "time"))
    out.append(translate(
        "IT-PP-25", "翻译成英文。", "他坐在我旁边。",
        ["He sat beside me.", "He sat next to me."],
        ["beside", "me"], ["besides"],
        "beside 是“在旁边”，besides 是“除此之外”。", 4, "space"))
    out.append(fill(
        "IT-PP-26", "填入一个介词。",
        "She is good {{b1}} playing the piano.", "at", "be good at",
        "be good at doing sth。", 3, "collocation"))
    out.append(choice(
        "IT-PP-27", "选出正确的介词。", "___ his help, we finished the work on time.",
        [("a", "Under"), ("b", "With"), ("c", "By"), ("d", "In")], ["b"],
        "with one's help 表示“在某人的帮助下”。", 4, "collocation"))
    out.append(error_fix(
        "IT-PP-28", "句中有一处动词形式错误，改正它。",
        "He is used to get up early.", "get", "getting",
        "be used to doing 表示“习惯于”；used to do 才是“过去常常”。", 5, "gerund_after_prep"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-PP-1": ("teach", 1, "规则讲解：空间、时间、介词后的动词形式", []),
        "L-PP-2": ("drill", 2, "空间与时间介词选择", ids[0:8]),
        "L-PP-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-PP-4": ("apply", 4, "短语互换与固定搭配", ids[16:22]),
        "L-PP-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-PP-2", "L-PP-3", "L-PP-4"], "min_stars": 1,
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
        "code": "PREPOSITION-SPACE-TIME",
        "title": "介词",
        "stage": "junior",
        "cefr": "A2",
        "grade": "初一—高一",
        "category": "preposition",
        "summary": "空间介词、时间介词 in/on/at 与 for/since/by，以及介词后的 V-ing 与固定搭配。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-preposition",
        "source_ref": "chapter-10",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-PREPOSITION-LIVE",
            "title": "介词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-preposition（chapter-10）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-PREPOSITION", "title": "Unit 14 介词", "order": 14,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.preposition.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
