"""生成「倒装」语法点的完整 pack（1 点 / 5 关 / 28 题）。

1. 否定词前置（Never / Seldom / Little / Hardly…when / No sooner…than / Not until / Nowhere）；
2. only + 状语前置、so / neither 呼应、方位状语前置的全倒装；
3. 虚拟语气倒装（Were / Had / Should）与让步倒装。

    python3 build_inversion_pack.py --out ../pack.inversion.json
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

POINT_ID = "G-INVERSION"
EK = "error_kind:inversion"

TEACH_CARDS = [
    {
        "title": "否定词放句首：助动词提前",
        "body_md": "**never / seldom / rarely / little / hardly / nowhere / not until / no sooner** 放句首时，"
        "句子要**部分倒装**：把助动词（do / does / did / have / has / had / can / will）提到主语前。\n\n"
        "- **Never have I** seen such a film.\n"
        "- **Seldom does he** go to the cinema.\n"
        "- **Little did she** know about it.\n"
        "- **Nowhere else can you** find such food.\n\n"
        "**两个固定搭配，时态要对上**：\n"
        "- **Hardly had** he reached the station **when** the train left.（had done … when）\n"
        "- **No sooner had** he got home **than** it began to rain.（had done … than）\n\n"
        "**Not until** 放句首时，倒装的是**主句**：\n"
        "- **Not until** midnight **did he** go home.",
        "examples": [
            {"en": "Never have I seen such a film.", "zh": "我从未看过这样的电影。"},
            {"en": "No sooner had he got home than it began to rain.", "zh": "他刚到家就下雨了。"},
            {"en": "Not until midnight did he go home.", "zh": "直到半夜他才回家。"},
        ],
        "pitfall": "hardly…when 与 no sooner…than 不能互换连词；从句用过去完成时，主句用一般过去时。",
    },
    {
        "title": "only + 状语前置，so / neither 呼应",
        "body_md": "**1. only + 状语放句首**，主句部分倒装（only 修饰主语时不倒装）：\n"
        "- **Only then did I** realize my mistake.\n"
        "- **Only by working hard can you** succeed.\n"
        "- **Only when he came back did he** tell me the truth.\n"
        "- 对比：**Only he** knows the answer.（only 修饰主语 he，不倒装）\n\n"
        "**2. so / neither / nor 表示“也一样 / 也不”**：\n"
        "- —I like music. —**So do I.**\n"
        "- —He can't swim. —**Neither can I.**\n"
        "- 注意与“确实如此”区分：—He works hard. —**So he does.**（不倒装）\n\n"
        "**3. 方位副词放句首用全倒装**（谓语整个提前）：\n"
        "- **Here comes the bus.** / **Away flew the birds.**\n"
        "- 主语是代词时不倒装：**Here it is.**",
        "examples": [
            {"en": "Only by working hard can you succeed.", "zh": "只有努力才能成功。"},
            {"en": "So do I.", "zh": "我也是。"},
            {"en": "Here comes the bus.", "zh": "公交车来了。"},
        ],
        "pitfall": "only 修饰主语时不倒装；so 表示“确实如此”时也不倒装。",
    },
    {
        "title": "虚拟倒装与让步倒装",
        "body_md": "**1. 省略 if 的虚拟倒装**（if 从句里有 were / had / should 才能倒装）：\n"
        "- **Were** I you, I would accept it. = If I were you…\n"
        "- **Had** he left earlier, he would have caught the train.\n"
        "- **Should** it rain tomorrow, we would stay at home.\n"
        "- 倒装后**不能再加 if**。\n\n"
        "**2. 让步倒装：形容词 / 副词 / 名词 + as / though + 主语 + 谓语**\n"
        "- **Tired as he was**, he kept working.\n"
        "- **Child as he is**, he knows a lot.（名词提前时不加冠词）\n\n"
        "**3. 常见错误清单**\n"
        "- 只把否定词放句首，忘了提前助动词：~~Never I have seen~~\n"
        "- 否定词前置后仍用陈述语序：~~Little he knows~~",
        "examples": [
            {"en": "Were I you, I would accept it.", "zh": "如果我是你，我会接受。"},
            {"en": "Tired as he was, he kept working.", "zh": "虽然累，他还是继续工作。"},
            {"en": "Child as he is, he knows a lot.", "zh": "虽然还是个孩子，他却懂得很多。"},
        ],
        "pitfall": "虚拟倒装只能由 Were / Had / Should 开头；普通动词不能提前。",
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

    # ---- drill 1：否定词与固定搭配（8）----
    out.append(choice(
        "IT-IN-01", "选出正确的语序。", "Never ___ such a beautiful place.",
        [("a", "I have seen"), ("b", "have I seen"), ("c", "I saw"), ("d", "did I saw")], ["b"],
        "Never 放句首要部分倒装：have + 主语。", 2, "negative"))
    out.append(fill(
        "IT-IN-02", "填入正确的助动词。",
        "Seldom {{b1}} he go to the cinema.", "does", "第三人称单数",
        "一般现在时的部分倒装借 does。", 2, "negative"))
    out.append(choice(
        "IT-IN-03", "选出正确的语序。", "Hardly ___ the station when the train left.",
        [("a", "I had reached"), ("b", "had I reached"), ("c", "did I reach"), ("d", "I reached")], ["b"],
        "hardly…when 用过去完成时，had 提前。", 4, "hardly_when"))
    out.append(choice(
        "IT-IN-04", "选出正确的语序。", "No sooner ___ home than it began to rain.",
        [("a", "he had got"), ("b", "had he got"), ("c", "did he get"), ("d", "he got")], ["b"],
        "no sooner…than 同样用 had done，且 had 提前。", 4, "no_sooner"))
    out.append(fill(
        "IT-IN-05", "填入正确的助动词。",
        "Only then {{b1}} I realize my mistake.", "did", "only + 状语",
        "only + 状语放句首，主句部分倒装，过去时借 did。", 3, "only"))
    out.append(choice(
        "IT-IN-06", "选出正确的语序。", "Only by working hard ___.",
        [("a", "you can succeed"), ("b", "can you succeed"),
         ("c", "you will can succeed"), ("d", "do you can succeed")], ["b"],
        "only + 方式状语放句首，情态动词 can 提前。", 3, "only"))
    out.append(choice(
        "IT-IN-07", "选出正确的回答。", "—I like music. —___.",
        [("a", "So I do"), ("b", "So do I"), ("c", "So am I"), ("d", "Neither do I")], ["b"],
        "表示“我也一样”用 So + 助动词 + 主语。", 2, "so_echo"))
    out.append(choice(
        "IT-IN-08", "选出正确的语序。", "Here ___ the bus!",
        [("a", "comes"), ("b", "come"), ("c", "is coming"), ("d", "does come")], ["a"],
        "方位副词放句首用全倒装，主语 the bus 是单数，用 comes。", 2, "full"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-IN-09", "句中有一处倒装错误，改正它。",
        "Never I have seen such a film.", "I have", "have I",
        "否定词放句首，助动词提到主语前。", 3, "negative"))
    out.append(error_fix(
        "IT-IN-10", "句中有一处倒装错误，改正它。",
        "Little he knows about it.", "he knows", "does he know",
        "一般现在时倒装需要 does，动词还原。", 4, "negative"))
    out.append(error_fix(
        "IT-IN-11", "句中有一处倒装错误，改正它。",
        "Not until he left I realized the truth.", "I realized", "did I realize",
        "not until 放句首，主句倒装。", 4, "not_until"))
    out.append(error_fix(
        "IT-IN-12", "句中有一处倒装错误，改正它。",
        "Only when he came back he told me the truth.", "he told", "did he tell",
        "only + 状语从句放句首，主句部分倒装。", 4, "only"))
    out.append(error_fix(
        "IT-IN-13", "句中有一处倒装错误，改正它。",
        "Neither I am a doctor.", "I am", "am I",
        "Neither 放句首表“也不”，要倒装。", 3, "so_echo"))

    out.append(build_sentence(
        "IT-IN-14", "把词块排成一句通顺的英文。",
        [("t1", "Never"), ("t2", "have"), ("t3", "I"), ("t4", "seen"),
         ("t5", "such"), ("t6", "beautiful"), ("t7", "scenery"), ("t8", "I have")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
        "我从未见过这么美的风景。",
        "Never 放句首，have 提前。", 3, "negative"))
    out.append(build_sentence(
        "IT-IN-15", "把词块排成一句通顺的英文。",
        [("t1", "Only"), ("t2", "by"), ("t3", "working"), ("t4", "hard"),
         ("t5", "can"), ("t6", "you"), ("t7", "succeed"), ("t8", "you can")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
        "只有努力工作，你才能成功。",
        "only + 方式状语前置，情态动词提前。", 4, "only"))
    out.append(build_sentence(
        "IT-IN-16", "把词块排成一句通顺的英文。",
        [("t1", "No"), ("t2", "sooner"), ("t3", "had"), ("t4", "he"),
         ("t5", "got"), ("t6", "home"), ("t7", "than"), ("t8", "it"),
         ("t9", "began"), ("t10", "to"), ("t11", "rain"), ("t12", "when")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10", "t11"],
        "他刚到家就下雨了。",
        "no sooner…than，且 had 提前。", 5, "no_sooner"))

    # ---- apply：改写（6）----
    out.append(transform(
        "IT-IN-17", "把 never 放到句首改写。",
        "I have never heard such a story.", "改成倒装句",
        ["Never have I heard such a story."],
        "never 前置 → have I heard。", 4, "negative"))
    out.append(transform(
        "IT-IN-18", "用 not until 放句首改写。",
        "He didn't realize the danger until then.", "改成倒装句",
        ["Not until then did he realize the danger."],
        "not until 前置，主句用 did he realize。", 4, "not_until"))
    out.append(fill(
        "IT-IN-19", "填入正确的助动词。",
        "Only in this way {{b1}} we solve the problem.", "can", "情态动词",
        "only + 方式状语前置，can 提前。", 3, "only"))
    out.append(choice(
        "IT-IN-20", "选出正确的形式填空。", "___ I you, I would accept it.",
        [("a", "Was"), ("b", "Were"), ("c", "If"), ("d", "Am")], ["b"],
        "省略 if 的虚拟倒装，were 提前。", 4, "virtual"))
    out.append(choice(
        "IT-IN-21", "选出正确的形式填空。", "Hardly had she sat down ___ the phone rang.",
        [("a", "than"), ("b", "then"), ("c", "when"), ("d", "that")], ["c"],
        "hardly…when 固定搭配。", 4, "hardly_when"))
    out.append(translate(
        "IT-IN-22", "翻译成英文，用倒装。", "我也不会去。",
        ["Neither will I go.", "Neither will I."],
        ["Neither"], ["Also I"],
        "Neither + 助动词 + 主语。", 4, "so_echo"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-IN-23", "选出正确的语序。", "Never ___ he been to Beijing.",
        [("a", "has"), ("b", "have"), ("c", "did"), ("d", "does")], ["a"],
        "主语 he 是单数，现在完成时用 has。", 3, "negative"))
    out.append(error_fix(
        "IT-IN-24", "句中有一处倒装错误，改正它。",
        "Only then he understood what I meant.", "he understood", "did he understand",
        "only then 放句首，主句倒装。", 5, "only"))
    out.append(translate(
        "IT-IN-25", "翻译成英文，用 not until 开头。", "直到午夜他才回家。",
        ["Not until midnight did he go home."],
        ["Not until", "did he"], ["he went"],
        "not until 前置，主句用 did + 原形。", 5, "not_until"))
    out.append(fill(
        "IT-IN-26", "填入正确的助动词。",
        "So loudly {{b1}} he speak that everyone heard him.", "did", "so + 副词前置",
        "so + 副词放句首，主句倒装。", 5, "so_echo"))
    out.append(choice(
        "IT-IN-27", "选出正确的形式填空。", "___ it rain tomorrow, we would stay at home.",
        [("a", "Should"), ("b", "Would"), ("c", "Will"), ("d", "Did")], ["a"],
        "省略 if 的虚拟倒装：Should it rain tomorrow。", 5, "virtual"))
    out.append(error_fix(
        "IT-IN-28", "句中有一处倒装错误，改正它。",
        "Hardly I had got home when it began to rain.", "I had", "had I",
        "hardly 放句首，had 提前。", 5, "hardly_when"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-IN-1": ("teach", 1, "规则讲解：否定词前置、only 与 so/neither、虚拟倒装", []),
        "L-IN-2": ("drill", 2, "否定词与固定搭配", ids[0:8]),
        "L-IN-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-IN-4": ("apply", 4, "整句改写与虚拟倒装", ids[16:22]),
        "L-IN-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-IN-2", "L-IN-3", "L-IN-4"], "min_stars": 1,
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
        "code": "INVERSION",
        "title": "倒装",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高二—高三",
        "category": "special",
        "summary": "否定词前置、only 与 so/neither 呼应、方位状语全倒装、虚拟与让步倒装。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-inversion",
        "source_ref": "chapter-15",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-INVERSION-LIVE",
            "title": "倒装（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-inversion（chapter-15 延伸）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-INVERSION", "title": "Unit 20 倒装", "order": 20,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.inversion.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
