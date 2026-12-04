"""生成「副词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

覆盖初高中会考的：
1. 方式副词：-ly 的构成、位置（动词后 / 宾语后，不夹在动词和宾语之间）、well 与 good、late/lately、hard/hardly；
2. 程度副词：very / too / enough（后置）/ so / such，too…to 与 so…that 的转换；
3. 修饰句子的副词：Luckily / However / Therefore 的位置与标点，以及 however 不能当连词用。

    python3 build_adverb_pack.py --out ../pack.adverb.json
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

POINT_ID = "G-ADVERB"
EK = "error_kind:adverb"

TEACH_CARDS = [
    {
        "title": "方式副词：修饰“怎么做”，位置有讲究",
        "body_md": "方式副词多由形容词加 **-ly** 变成：quick → quickly、careful → carefully、happy → happily。\n\n"
        "**位置**\n"
        "- 动词后：She sings **beautifully**.\n"
        "- 有宾语时放**宾语后**：He speaks English **well**.（不是 ~~speaks well English~~）\n"
        "- 放句首或句末表示强调都可以：**Slowly** he opened the door.\n\n"
        "**几个必考的特殊形式**\n"
        "- good 是形容词，修饰动词要用 **well**：He plays football **well**.\n"
        "- **hard**（努力地）与 hardly（几乎不）意思相反：He works **hard**. / He **hardly** works.\n"
        "- **late**（晚）与 lately（最近）不同：He arrived **late**. / I haven't seen him **lately**.\n"
        "- fast、early、high、straight 形容词副词同形：He runs **fast**.",
        "examples": [
            {"en": "She sings beautifully.", "zh": "她唱得很好听。"},
            {"en": "He speaks English well.", "zh": "他英语说得好。"},
            {"en": "He works hard but hardly talks.", "zh": "他工作努力，但几乎不说话。"},
        ],
        "pitfall": "不能用形容词代替副词（~~sings beautiful~~）；也不能把副词塞进动词和宾语中间。",
    },
    {
        "title": "程度副词：too、enough、so、such 各管一段",
        "body_md": "**1. very / quite / rather** 修饰形容词或副词，放在**前面**：very cold、quite good。\n\n"
        "**2. too** 表示“太……（以致不能）”：\n"
        "- The box is **too heavy** (for me) **to carry**.\n"
        "- too 后面跟形容词，**不能**跟名词。\n\n"
        "**3. enough** 修饰形容词 / 副词时要**后置**：\n"
        "- He is old **enough** to drive. ✔ / ~~enough old~~ ✘\n"
        "- 修饰名词时放前面：**enough money**。\n\n"
        "**4. so / such**\n"
        "- **so + 形容词 / 副词**：so heavy、so quickly\n"
        "- **such + a/an + 形容词 + 名词**：such a heavy box、such beautiful weather（不可数不加 a）\n"
        "- 结果状语：so … **that** / such … **that**\n\n"
        "**5. 修饰比较级**只能用 much / far / a lot / even / a little，不能用 very。",
        "examples": [
            {"en": "The box is too heavy for me to carry.", "zh": "这箱子太重了，我搬不动。"},
            {"en": "He is old enough to drive.", "zh": "他年龄够大，可以开车了。"},
            {"en": "It was such a hot day that we stayed indoors.", "zh": "那天太热了，我们都待在室内。"},
        ],
        "pitfall": "enough 修饰形容词必须后置；such 后面有名词，so 后面只能是形容词或副词。",
    },
    {
        "title": "修饰句子的副词：评注与连接",
        "body_md": "有一类副词不修饰某个词，而是修饰**整句**，通常放**句首**并用逗号隔开：\n\n"
        "- **Luckily**, nobody was hurt.（评注：幸运的是）\n"
        "- **Frankly**, I don't agree.（坦白说）\n"
        "- **Unfortunately**, the train had left.\n\n"
        "另一类是**连接副词**，用来表明两句之间的逻辑：\n\n"
        "- **However**（然而）、**Therefore**（因此）、**Besides**（此外）、**Otherwise**（否则）\n"
        "- 位置：句首 + 逗号，或句中用逗号夹住。\n\n"
        "**关键区别**：however / therefore 是**副词**，不能像 but / so 那样直接连接两个句子。\n"
        "- 错：~~He was tired, however he kept working.~~\n"
        "- 对：He was tired. **However**, he kept working. / He was tired; **however**, he kept working.\n"
        "- 要保留一个逗号时，用连词：He was tired, **but** he kept working.",
        "examples": [
            {"en": "Luckily, nobody was hurt.", "zh": "幸运的是，没有人受伤。"},
            {"en": "He was tired; however, he kept working.", "zh": "他很累，但仍然继续工作。"},
            {"en": "It rained hard; therefore, the match was put off.", "zh": "雨下得很大，因此比赛推迟了。"},
        ],
        "pitfall": "“逗号 + however + 句子”是最常见的中式写法；however 前必须是句号或分号，或者改用 but。",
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

    # ---- drill 1：方式副词与程度副词（8）----
    out.append(choice(
        "IT-AV-01", "选出正确的形式填空。", "She sings ___.",
        [("a", "beautiful"), ("b", "beautifully"), ("c", "beauty"), ("d", "beautify")], ["b"],
        "修饰动词 sing 要用副词 beautifully。", 1, "manner"))
    out.append(choice(
        "IT-AV-02", "选出正确的形式填空。", "He speaks English ___.",
        [("a", "good"), ("b", "well"), ("c", "nice"), ("d", "fine")], ["b"],
        "good 是形容词，修饰动词要用 well。", 1, "well_good"))
    out.append(fill(
        "IT-AV-03", "填入副词（与 hard 同形）。",
        "He works {{b1}} every day.", "hard", "努力地",
        "hard 本身就是副词；hardly 意为“几乎不”。", 2, "hard_hardly"))
    out.append(choice(
        "IT-AV-04", "选出正确的形式填空。", "The train arrived five minutes ___.",
        [("a", "lately"), ("b", "late"), ("c", "later"), ("d", "latest")], ["b"],
        "late 是“晚”，lately 是“最近”。", 2, "late_lately"))
    out.append(choice(
        "IT-AV-05", "选出正确的形式填空。", "The box is ___ heavy for me to carry.",
        [("a", "too"), ("b", "very"), ("c", "enough"), ("d", "such")], ["a"],
        "too + 形容词 + to do，表示“太……以致不能”。", 2, "too_to"))
    out.append(fill(
        "IT-AV-06", "填入一个词，表示“足够”。",
        "He is old {{b1}} to drive a car.", "enough", "后置",
        "enough 修饰形容词要后置：old enough。", 2, "enough"))
    out.append(choice(
        "IT-AV-07", "选出正确的形式填空。", "She is ___ a kind girl.",
        [("a", "so"), ("b", "such"), ("c", "very"), ("d", "too")], ["b"],
        "such + a + 形容词 + 名词；so 后面不能直接跟名词。", 3, "so_such"))
    out.append(choice(
        "IT-AV-08", "选出正确的形式填空。", "He runs ___ faster than me.",
        [("a", "very"), ("b", "much"), ("c", "too"), ("d", "so")], ["b"],
        "修饰比较级用 much / far / a lot，不能用 very。", 2, "degree_cmp"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-AV-09", "句中有一处词形错误，改正它。",
        "She sings beautiful.", "beautiful", "beautifully",
        "修饰动词 sing 要用副词。", 2, "manner"))
    out.append(error_fix(
        "IT-AV-10", "句中有一处词形错误，改正它。",
        "He did good in the exam.", "good", "well",
        "修饰动词 did 要用副词 well。", 2, "well_good"))
    out.append(error_fix(
        "IT-AV-11", "句中有一处语序错误，改正它。",
        "The room is enough big for us.", "enough big", "big enough",
        "enough 修饰形容词要后置。", 3, "enough"))
    out.append(error_fix(
        "IT-AV-12", "句中有一处语序错误，改正它。",
        "I like very much this song.", "like very much this song", "like this song very much",
        "有宾语时方式/程度副词放宾语之后。", 4, "manner"))
    out.append(error_fix(
        "IT-AV-13", "句中有一处连词/副词误用，改正它。",
        "However he was tired, he kept working.", "However", "Although",
        "引导让步从句要用连词 Although；However 是副词，不能引导从句。", 4, "sentence_adv"))

    out.append(build_sentence(
        "IT-AV-14", "把词块排成一句通顺的英文。",
        [("t1", "runs"), ("t2", "He"), ("t3", "very"), ("t4", "fast"),
         ("t5", "fastly"), ("t6", "much")],
        ["t2", "t1", "t3", "t4"],
        "他跑得非常快。",
        "fast 形容词副词同形，没有 fastly。", 2, "manner"))
    out.append(build_sentence(
        "IT-AV-15", "把词块排成一句通顺的英文。",
        [("t1", "speaks"), ("t2", "She"), ("t3", "English"), ("t4", "very"),
         ("t5", "well"), ("t6", "good")],
        ["t2", "t1", "t3", "t4", "t5"],
        "她英语说得很好。",
        "副词放宾语 English 之后；good 是形容词。", 3, "well_good"))
    out.append(build_sentence(
        "IT-AV-16", "把词块排成一句通顺的英文。",
        [("t1", "The"), ("t2", "box"), ("t3", "is"), ("t4", "too"),
         ("t5", "heavy"), ("t6", "for"), ("t7", "me"), ("t8", "to"),
         ("t9", "carry"), ("t10", "it")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
        "这箱子太重了，我搬不动。",
        "too + 形容词 + for sb + to do。", 3, "too_to"))

    # ---- apply：so/such 互改、句首副词（6）----
    out.append(transform(
        "IT-AV-17", "用 such 改写句子。",
        "He is a very clever boy.", "改成 such + a + 形容词 + 名词",
        ["He is such a clever boy."],
        "very 不能直接换成 such，必须调整成 such a clever boy。", 4, "so_such"))
    out.append(transform(
        "IT-AV-18", "用 too…to 改写句子。",
        "The box is so heavy that I can't carry it.", "改成 too…to 结构",
        ["The box is too heavy for me to carry.", "The box is too heavy for me to carry it."],
        "so…that 与 too…to 可以互换：too heavy for me to carry。", 4, "too_to"))
    out.append(fill(
        "IT-AV-19", "填入一个词。",
        "He was {{b1}} tired that he fell asleep at once.", "so", "so + 形容词 + that",
        "so + 形容词 + that 引导结果状语从句。", 3, "so_such"))
    out.append(choice(
        "IT-AV-20", "选出正确的形式填空。", "___ , nobody was hurt in the accident.",
        [("a", "Lucky"), ("b", "Luckily"), ("c", "Luck"), ("d", "Unlucky")], ["b"],
        "修饰整句用副词 Luckily，放句首加逗号。", 2, "sentence_adv"))
    out.append(choice(
        "IT-AV-21", "选出正确的形式填空。", "He studied hard; ___ , he passed the exam.",
        [("a", "because"), ("b", "although"), ("c", "therefore"), ("d", "so")], ["c"],
        "分号后用连接副词 therefore；so 是连词，不能跟在分号后。", 4, "sentence_adv"))
    out.append(translate(
        "IT-AV-22", "翻译成英文。", "他英语说得比她好。",
        ["He speaks English better than she does."],
        ["better than"], ["good than"],
        "修饰动词用 well，比较级 better + than。", 4, "well_good"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-AV-23", "选出正确的形式填空。", "The film was ___ that we all cried.",
        [("a", "so moving"), ("b", "such moving"), ("c", "so a moving"), ("d", "very moving")], ["a"],
        "so + 形容词 + that；such 后面要有名词。", 4, "so_such"))
    out.append(error_fix(
        "IT-AV-24", "句中有一处冠词多余，改正它。",
        "We had such a beautiful weather yesterday.", "such a beautiful weather", "such beautiful weather",
        "weather 不可数，such 后面不加 a。", 5, "so_such"))
    out.append(translate(
        "IT-AV-25", "翻译成英文。", "他跑得比我快得多。",
        ["He runs much faster than I do.", "He runs much faster than me."],
        ["much faster", "than"], ["very faster"],
        "much 修饰比较级；faster 修饰动词 runs。", 4, "degree_cmp"))
    out.append(fill(
        "IT-AV-26", "填入一个词。",
        "It was {{b1}} a hot day that we stayed indoors.", "such", "such + a + 形容词 + 名词",
        "有名词 day，用 such a hot day。", 4, "so_such"))
    out.append(choice(
        "IT-AV-27", "选出正确的形式填空。", "He is ___ tired to walk any further.",
        [("a", "too"), ("b", "enough"), ("c", "very"), ("d", "so")], ["a"],
        "too tired to walk：太累走不动了。", 3, "too_to"))
    out.append(error_fix(
        "IT-AV-28", "句中有一处词义错误，改正它。",
        "He arrived lately for the meeting.", "lately", "late",
        "late 是“迟到地”，lately 是“最近”。", 5, "late_lately"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-AV-1": ("teach", 1, "规则讲解：方式副词、程度副词、修饰句子的副词", []),
        "L-AV-2": ("drill", 2, "方式副词与程度副词选择", ids[0:8]),
        "L-AV-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-AV-4": ("apply", 4, "so/such 与 too…to 互改、句首副词", ids[16:22]),
        "L-AV-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-AV-2", "L-AV-3", "L-AV-4"], "min_stars": 1,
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
        "code": "ADVERB-MANNER-DEGREE",
        "title": "副词",
        "stage": "junior",
        "cefr": "A2",
        "grade": "初二—高一",
        "category": "morphology",
        "summary": "方式副词的位置与 well/hard/late 辨析、too/enough/so/such、修饰整句的副词。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-adverb",
        "source_ref": "chapter-08",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ADVERB-LIVE",
            "title": "副词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-adverb（chapter-08）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ADVERB", "title": "Unit 13 副词", "order": 13,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.adverb.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
