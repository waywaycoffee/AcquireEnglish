"""生成「虚拟语气」语法点的完整 pack（1 点 / 5 关 / 28 题）。

覆盖初高中真正会考的四种：
1. if 虚拟（与现在/将来相反、与过去相反）；
2. 省略 if 的倒装（Were I… / Had he… / Should it…）；
3. wish 从句；
4. suggest / demand / It is necessary 后的 (should) do，以及 It's time sb did。

    python3 build_mood_pack.py --out ../pack.mood.live.json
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

POINT_ID = "G-MOOD"
EK = "error_kind:subjunctive"

TEACH_CARDS = [
    {
        "title": "虚拟语气就是“说反了”：时态往过去推一格",
        "body_md": "陈述事实用正常时态；与事实相反，就把时态**整体往前推一格**：\n\n"
        "| 与什么相反 | if 从句 | 主句 |\n|---|---|---|\n"
        "| 现在 | 一般过去时（be 用 were） | would / could / might + 动词原形 |\n"
        "| 过去 | had + 过去分词 | would have + 过去分词 |\n"
        "| 将来 | 一般过去时 / were to do / should do | would + 动词原形 |\n\n"
        "例：\n\n"
        "- If I **were** you, I **would accept** the offer.（现在不是）\n"
        "- If he **had left** earlier, he **would have caught** the train.（过去没早走）\n\n"
        "铁律：if 虚拟里的 be **一律用 were**，不管主语是第几人称。",
        "examples": [
            {"en": "If I were you, I would accept the offer.", "zh": "如果我是你，我会接受这个提议。"},
            {"en": "If he had left earlier, he would have caught the train.", "zh": "如果他早点走，就赶上火车了。"},
            {"en": "If it rained tomorrow, we would stay at home.", "zh": "万一明天下雨，我们就待在家里。"},
        ],
        "pitfall": "最常见的错法是“半虚拟”：从句用过去式，主句却用 would have done。两边时态必须配套。",
    },
    {
        "title": "省略 if 就要倒装",
        "body_md": "if 从句里有 **were / had / should** 时，可以省略 if，把它们提到句首：\n\n"
        "- **Were** I you, I would ask for help. = If I were you…\n"
        "- **Had** he arrived earlier, he could have seen her. = If he had arrived earlier…\n"
        "- **Should** it rain tomorrow, we would stay at home. = If it should rain…\n\n"
        "注意三点：\n\n"
        "1. 只有 were / had / should 能提前，普通动词不行（~~Studied he harder~~ 是错的）；\n"
        "2. 提前后**不能再加 if**；\n"
        "3. 主句结构不变，仍然是 would / could / might + 动词原形。",
        "examples": [
            {"en": "Were I you, I would ask for help.", "zh": "如果我是你，我会求助。"},
            {"en": "Had he arrived earlier, he could have seen her.", "zh": "如果他早到一点，就能见到她了。"},
            {"en": "Should it rain tomorrow, we would stay at home.", "zh": "万一明天下雨，我们就待在家里。"},
        ],
        "pitfall": "Had he arrived 不能写成 Had he arrived, if…，倒装和 if 只能留一个。",
    },
    {
        "title": "三个固定句型：wish / (should) do / It's time",
        "body_md": "**1. wish + 从句**（表示做不到的愿望，时态同样往前推）\n"
        "- I wish I **were** taller.（现在）\n"
        "- I wish I **had taken** his advice.（过去）\n"
        "- I wish it **would** stop raining.（将来，希望改变）\n\n"
        "**2. suggest / demand / insist / order / It is necessary(important) that + (should) do**\n"
        "- The teacher suggested that we **(should) start** at once.\n"
        "- It is necessary that he **(should) hand** in the report.\n"
        "  这里用动词原形，不加 -s、不用过去式。\n\n"
        "**3. It's (high) time sb did sth**\n"
        "- It's time we **went** home.（该回家了）",
        "examples": [
            {"en": "I wish I had taken his advice.", "zh": "我真希望当初听了他的建议。"},
            {"en": "The teacher suggested that we start at once.", "zh": "老师建议我们立刻开始。"},
            {"en": "It's time we went home.", "zh": "我们该回家了。"},
        ],
        "pitfall": "suggest 表示“建议”才用 (should) do；表示“暗示、表明”时用正常时态。",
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

    # ---- drill 1：if 虚拟的三个时间（8）----
    out.append(choice(
        "IT-MD-01", "选出正确的形式填空。", "If I ___ you, I would accept the offer.",
        [("a", "am"), ("b", "was"), ("c", "were"), ("d", "will be")], ["c"],
        "if 虚拟中 be 一律用 were，不看人称。", 1, "if_present"))
    out.append(choice(
        "IT-MD-02", "选出正确的形式填空。", "If it ___ tomorrow, we would stay at home.",
        [("a", "rains"), ("b", "rained"), ("c", "will rain"), ("d", "has rained")], ["b"],
        "与将来相反：从句用一般过去时，主句 would + 原形。", 2, "if_future"))
    out.append(fill(
        "IT-MD-03", "填入正确的助动词。",
        "If he had left earlier, he {{b1}} have caught the train.", "would", "would have done",
        "与过去相反：主句用 would have + 过去分词。", 2, "if_past"))
    out.append(choice(
        "IT-MD-04", "选出正确的形式填空。", "If she ___ harder, she would have passed.",
        [("a", "worked"), ("b", "had worked"), ("c", "works"), ("d", "would work")], ["b"],
        "与过去相反：从句用 had + 过去分词。", 3, "if_past"))
    out.append(fill(
        "IT-MD-05", "填入正确的形式。",
        "I wish I {{b1}} taller.", "were", "be 动词",
        "wish 表示与现在相反，用过去式，be 用 were。", 2, "wish"))
    out.append(choice(
        "IT-MD-06", "选出正确的形式填空。", "I wish I ___ his advice last year.",
        [("a", "took"), ("b", "take"), ("c", "had taken"), ("d", "would take")], ["c"],
        "wish 表示与过去相反，用 had + 过去分词。", 3, "wish"))
    out.append(choice(
        "IT-MD-07", "选出正确的形式填空。", "It's time we ___ home.",
        [("a", "go"), ("b", "went"), ("c", "will go"), ("d", "have gone")], ["b"],
        "It's time sb did sth，从句用一般过去时。", 3, "its_time"))
    out.append(fill(
        "IT-MD-08", "填入动词的正确形式（不加 should）。",
        "The teacher suggested that we {{b1}} at once.", "start", "suggest + (should) do",
        "suggest 表示建议，从句用动词原形。", 3, "should_do"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-MD-09", "句中有一处虚拟语气错误，改正它。",
        "If I was you, I would not do that.", "was", "were",
        "if 虚拟中 be 用 were。", 2, "if_present"))
    out.append(error_fix(
        "IT-MD-10", "句中有一处虚拟语气错误，改正它。",
        "If he studied harder, he would have passed the exam.",
        "studied", "had studied",
        "主句是 would have done，从句必须是 had done，两边要配套。", 3, "mixed"))
    out.append(error_fix(
        "IT-MD-11", "句中有一处虚拟语气错误，改正它。",
        "If it will rain tomorrow, we would stay at home.",
        "will rain", "rained",
        "与将来相反用一般过去时，不用 will。", 3, "if_future"))
    out.append(error_fix(
        "IT-MD-12", "句中有一处虚拟语气错误，改正它。",
        "I wish I can fly.", "can", "could",
        "wish 从句时态要往前推：can → could。", 2, "wish"))
    out.append(error_fix(
        "IT-MD-13", "句中有一处虚拟语气错误，改正它。",
        "He suggested that we went there by bus.", "went", "go",
        "suggest 表示建议，从句用动词原形 go。", 3, "should_do"))

    out.append(build_sentence(
        "IT-MD-14", "把词块排成一句通顺的英文。",
        [("t1", "you"), ("t2", "I"), ("t3", "If"), ("t4", "were"),
         ("t5", "would"), ("t6", "tell"), ("t7", "the truth"), ("t8", "was"),
         ("t9", "I")],
        ["t3", "t2", "t4", "t1", "t9", "t5", "t6", "t7"],
        "如果我是你，我会说实话。",
        "if 虚拟 be 用 were，主句 would + 原形；was 是干扰项。", 3, "if_present"))
    out.append(build_sentence(
        "IT-MD-15", "把词块排成一句通顺的英文。",
        [("t1", "wish"), ("t2", "I"), ("t3", "studied"), ("t4", "harder"),
         ("t5", "I"), ("t6", "had"), ("t7", "have")],
        ["t2", "t1", "t5", "t6", "t3", "t4"],
        "我真希望我当初更努力些。",
        "wish 表示与过去相反用 had studied。", 4, "wish"))
    out.append(build_sentence(
        "IT-MD-16", "把词块排成一句通顺的英文。",
        [("t1", "earlier"), ("t2", "If"), ("t3", "left"), ("t4", "he"),
         ("t5", "had"), ("t6", "would"), ("t7", "caught"), ("t8", "have"),
         ("t9", "the bus"), ("t10", "has"), ("t11", "he")],
        ["t2", "t4", "t5", "t3", "t1", "t11", "t6", "t8", "t7", "t9"],
        "如果他早点出发，就赶上公交车了。",
        "与过去相反：had left … would have caught。", 4, "if_past"))

    # ---- apply：改写与倒装（6）----
    out.append(transform(
        "IT-MD-17", "用虚拟语气改写句子（与现在相反）。",
        "I don't have enough time, so I can't finish it.", "用 if 虚拟改写",
        ["If I had enough time, I would finish it."],
        "现在没有时间 → 从句 had，主句 would + 原形。", 4, "if_present"))
    out.append(transform(
        "IT-MD-18", "用虚拟语气改写句子（与过去相反）。",
        "He didn't take my advice, so he failed.", "用 if 虚拟改写",
        ["If he had taken my advice, he wouldn't have failed."],
        "过去没听 → had taken … wouldn't have failed。", 4, "if_past"))
    out.append(fill(
        "IT-MD-19", "填入正确的助动词。",
        "If I {{b1}} known the answer, I would have told you.", "had", "与过去相反",
        "与过去相反：从句 had + 过去分词。", 3, "if_past"))
    out.append(fill(
        "IT-MD-20", "填入动词的正确形式。",
        "I would rather you {{b1}} tomorrow.", "came", "would rather + 从句",
        "would rather sb did sth，用一般过去时表将来。", 4, "would_rather"))
    out.append(choice(
        "IT-MD-21", "选出正确的形式填空。", "___ I you, I would ask for help.",
        [("a", "Were"), ("b", "Was"), ("c", "If"), ("d", "Am")], ["a"],
        "省略 if 后 were 提前，构成倒装。", 4, "inversion"))
    out.append(choice(
        "IT-MD-22", "选出正确的形式填空。", "___ he arrived earlier, he could have seen her.",
        [("a", "If"), ("b", "Had"), ("c", "Has"), ("d", "Have")], ["b"],
        "省略 if，had 提前构成倒装；不能同时保留 If。", 4, "inversion"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-MD-23", "选出正确的形式填空。", "If you had listened to me, you ___ into trouble.",
        [("a", "wouldn't get"), ("b", "wouldn't have got"),
         ("c", "didn't get"), ("d", "won't get")], ["b"],
        "与过去相反，主句用 would have + 过去分词。", 4, "if_past"))
    out.append(error_fix(
        "IT-MD-24", "句中有一处虚拟语气错误，改正它。",
        "I wish I have more free time.", "have", "had",
        "wish 与现在相反用一般过去时。", 4, "wish"))
    out.append(translate(
        "IT-MD-25", "翻译成英文，用 if 虚拟。", "如果我是你，我就接受这个建议。",
        ["If I were you, I would accept the advice."],
        ["were", "would"], ["was", "will"],
        "if 虚拟 be 用 were；主句 would + 原形。", 4, "if_present"))
    out.append(translate(
        "IT-MD-26", "翻译成英文，用 wish。", "我真希望我昨天早点来。",
        ["I wish I had come earlier yesterday."],
        ["wish", "had come"], ["came earlier"],
        "与过去相反用 had + 过去分词。", 4, "wish"))
    out.append(choice(
        "IT-MD-27", "选出正确的形式填空。", "It is necessary that he ___ the report at once.",
        [("a", "hands in"), ("b", "hand in"), ("c", "handed in"), ("d", "will hand in")], ["b"],
        "It is necessary that sb (should) do，用动词原形。", 5, "should_do"))
    out.append(error_fix(
        "IT-MD-28", "句中有一处虚拟语气错误，改正它。",
        "Had he studied hard, he would passed the exam.",
        "would passed", "would have passed",
        "与过去相反的主句是 would have + 过去分词。", 5, "if_past"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-MD-1": ("teach", 1, "规则讲解：三个时间、省略 if 倒装、wish 与 (should) do", []),
        "L-MD-2": ("drill", 2, "if 虚拟与 wish 的时态选择", ids[0:8]),
        "L-MD-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-MD-4": ("apply", 4, "改写、倒装与固定句型", ids[16:22]),
        "L-MD-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-MD-2", "L-MD-3", "L-MD-4"], "min_stars": 1,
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
        "code": "SUBJUNCTIVE-MOOD",
        "title": "虚拟语气",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高一—高二",
        "category": "modal",
        "summary": "if 虚拟三个时间、省略 if 的倒装、wish、suggest/necessary 后的 (should) do。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-mood",
        "source_ref": "chapter-09",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-MOOD-LIVE",
            "title": "虚拟语气（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-mood（chapter-09）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-MOOD", "title": "Unit 11 语气：虚拟语气", "order": 11,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.mood.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
