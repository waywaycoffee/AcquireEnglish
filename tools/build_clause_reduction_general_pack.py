"""生成「从句简化通则」语法点的完整 pack（1 点 / 5 关 / 28 题）。

讲的是四种从句简化共用的三条通则，不重复讲定语/名词/状语各自的细节：
1. 删连接词、删与主句相同（或泛指）的主语；
2. 动词降级：be 直接省略、主动用 -ing、被动用 -ed；
3. 动作有先后或已完成时保留 having done；主语不同时保留主语（独立主格）。

    python3 build_clause_reduction_general_pack.py --out ../pack.clause_reduction_general.json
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

POINT_ID = "G-CLAUSE-REDUCTION-GENERAL"
EK = "error_kind:reduction"

TEACH_CARDS = [
    {
        "title": "从句简化的三条通则",
        "body_md": "一个从句由“**连接词 + 主语 + 动词**”组成。简化就是把它压缩成短语：\n\n"
        "**第 1 步：删连接词**\n"
        "- When he was young → When young / Young…\n"
        "- Because he was ill → Being ill\n\n"
        "**第 2 步：处理主语**\n"
        "- 从句主语与主句主语**相同** → 删掉：\n"
        "  Because **he** was ill, **he** stayed at home. → Being ill, he stayed at home.\n"
        "- 从句主语是**泛指**（people / we / you）→ 也可删。\n"
        "- 主语**不同且特指** → 不能删，保留主语，形成“独立主格”：\n"
        "  **It being** rainy, the match was put off.\n\n"
        "**第 3 步：动词降级**\n"
        "- be 动词 → 直接省略：when he **was** young → when young\n"
        "- 主动 → **-ing**：because he **worked** hard → working hard\n"
        "- 被动 → **-ed**：because it **was built** in 1990 → built in 1990",
        "examples": [
            {"en": "Being ill, he stayed at home.", "zh": "因为病了，他待在家里。"},
            {"en": "Built in 1990, the bridge is still in use.", "zh": "这座桥建于 1990 年，至今仍在使用。"},
            {"en": "It being rainy, the match was put off.", "zh": "因为下雨，比赛推迟了。"},
        ],
        "pitfall": "简化后 -ing / -ed 的逻辑主语必须能对上主句主语，否则就是“悬垂分词”。",
    },
    {
        "title": "什么时候要保留 having done",
        "body_md": "简化不只看主动被动，还看**时间关系**：\n\n"
        "- 两个动作**同时**发生 → 用 -ing：**Walking** down the street, I met Tom.\n"
        "- 从句动作**先完成**，再到主句动作 → 用 **having done**：\n"
        "  **Having finished** his homework, he went out to play.\n"
        "- 被动且先完成 → **having been done**（口语常简化为 -ed）：\n"
        "  **Having been warned**, he was still careless.\n\n"
        "比较：\n"
        "- **Opening** the door, he walked in.（开门和走进几乎同时）\n"
        "- **Having opened** the door, he walked in.（先开门，再走进）\n\n"
        "还有一类用**不定式**：序数词 / 最高级 / 唯一 后面的定语从句，简化成 to do：\n"
        "- He is the first person **to arrive**.",
        "examples": [
            {"en": "Having finished his homework, he went out to play.", "zh": "写完作业后，他出去玩了。"},
            {"en": "Opening the door, he walked in.", "zh": "他打开门走了进去。"},
            {"en": "She is the first person to arrive.", "zh": "她是第一个到的人。"},
        ],
        "pitfall": "把“先发生”的动作写成 -ing，会让读者以为是同时发生的；这时必须用 having done。",
    },
    {
        "title": "简化的边界：这些情况不要简化",
        "body_md": "简化是“可选”的，不是必须的。以下情况保留从句更安全：\n\n"
        "1. **主语不同且特指**，又不想用独立主格：\n"
        "   Because **his mother** was ill, he stayed at home.（不要写成 Being ill, he stayed at home——那变成他病了）\n\n"
        "2. **需要保留明确的逻辑关系**时（尤其是 although 之外的连词）：\n"
        "   - although / though **可以**保留：Although tired, he kept working.\n"
        "   - because / since / as 简化后**要删掉**：Being tired, he stopped.\n\n"
        "3. **从句是 if 条件、且主语不同**时，别硬简化。\n\n"
        "**判断题的抓手**：先找 -ing 的逻辑主语，再看它能不能和主句主语对上；对不上就是错的。",
        "examples": [
            {"en": "Although tired, he kept working.", "zh": "虽然累，他还是继续工作。"},
            {"en": "Because his mother was ill, he stayed at home.", "zh": "因为母亲病了，他待在家里。"},
            {"en": "The man standing at the door is my uncle.", "zh": "站在门口的那个人是我叔叔。"},
        ],
        "pitfall": "although 可以保留，because 不能保留（~~Because being ill~~ 是错的）。",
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

    # ---- drill 1：主动 / 被动 / 完成（8）----
    out.append(choice(
        "IT-CR-01", "简化后应填入什么形式？", "___ from the moon, the earth looks blue.",
        [("a", "Seeing"), ("b", "Seen"), ("c", "To see"), ("d", "See")], ["b"],
        "地球是“被看”，用过去分词 Seen。", 2, "passive"))
    out.append(choice(
        "IT-CR-02", "简化后应填入什么形式？", "___ the news, she burst into tears.",
        [("a", "Heard"), ("b", "Hearing"), ("c", "To hear"), ("d", "Hear")], ["b"],
        "she 是“听到”的主动方，用 -ing。", 2, "active"))
    out.append(fill(
        "IT-CR-03", "用括号里的词填空（注意否定）。",
        "{{b1}} what to say, he kept silent.", "Not knowing", "not + -ing",
        "否定的分词把 not 放在最前面。", 3, "negative"))
    out.append(choice(
        "IT-CR-04", "简化后应填入什么形式？", "___ the work, he went home.",
        [("a", "Finishing"), ("b", "Having finished"), ("c", "Finished"),
         ("d", "To finish")], ["b"],
        "先完成工作，再回家，用 having done。", 3, "perfect"))
    out.append(fill(
        "IT-CR-05", "用括号里的词填空。",
        "The bridge {{b1}} in 1990 is still in use.", "built", "be + 过去分词",
        "桥是“被建”，用过去分词 built。", 2, "passive"))
    out.append(choice(
        "IT-CR-06", "选出逻辑主语一致的句子。", "下面哪一句是对的？",
        [("a", "Walking in the street, a car hit him."),
         ("b", "Walking in the street, he was hit by a car."),
         ("c", "Walked in the street, a car hit him."),
         ("d", "To walk in the street, a car hit him.")], ["b"],
        "-ing 的逻辑主语必须是主句主语 he。", 4, "dangling"))
    out.append(choice(
        "IT-CR-07", "下面哪一句不能简化成 -ing 短语？", "选出不能简化的一句。",
        [("a", "Because he was ill, he stayed at home."),
         ("b", "Because his mother was ill, he stayed at home."),
         ("c", "When he was young, he liked swimming."),
         ("d", "After he finished the work, he went home.")], ["b"],
        "从句主语 his mother 与主句主语 he 不同且特指，不能直接删。", 4, "boundary"))
    out.append(fill(
        "IT-CR-08", "用括号里的词填空。",
        "She is the first person {{b1}} at the meeting.", "to arrive", "序数词 + to do",
        "序数词后的定语从句简化成不定式。", 3, "infinitive"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-CR-09", "句中有一处分词形式错误，改正它。",
        "Walked along the road, I met an old friend.", "Walked", "Walking",
        "I 是主动走，用 -ing。", 3, "active"))
    out.append(error_fix(
        "IT-CR-10", "句中有一处分词形式错误，改正它。",
        "The window breaking by the boy was repaired.", "breaking", "broken",
        "窗户是被打破的，用过去分词。", 3, "passive"))
    out.append(error_fix(
        "IT-CR-11", "句中有一处分词形式错误，改正它。",
        "Not know what to do, he asked for help.", "Not know", "Not knowing",
        "否定分词用 Not + -ing。", 3, "negative"))
    out.append(error_fix(
        "IT-CR-12", "句中有一处动词形式错误，改正它。",
        "The man stands at the door is my teacher.", "stands", "standing",
        "定语从句简化：who stands → standing。", 3, "attributive"))
    out.append(error_fix(
        "IT-CR-13", "句中有一处悬垂分词，改正它。",
        "Standing at the top of the hill, the city looks beautiful.",
        "Standing", "Seen",
        "城市是“被看”，而且看的人不是城市，要用 Seen。", 5, "dangling"))

    out.append(build_sentence(
        "IT-CR-14", "把词块排成一句通顺的英文。",
        [("t1", "from"), ("t2", "Seen"), ("t3", "the"), ("t4", "top"),
         ("t5", "of"), ("t6", "the"), ("t7", "hill"), ("t8", "the"),
         ("t9", "city"), ("t10", "looks"), ("t11", "beautiful"), ("t12", "Seeing")],
        ["t2", "t1", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10", "t11"],
        "从山顶看，这座城市很美。",
        "城市是被看的对象，用 Seen。", 4, "passive"))
    out.append(build_sentence(
        "IT-CR-15", "把词块排成一句通顺的英文。",
        [("t1", "Having"), ("t2", "read"), ("t3", "the"), ("t4", "book"),
         ("t5", "I"), ("t6", "wrote"), ("t7", "a"), ("t8", "report"),
         ("t9", "Reading")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
        "读完这本书后，我写了篇报告。",
        "先读后写，用 Having read。", 4, "perfect"))
    out.append(build_sentence(
        "IT-CR-16", "把词块排成一句通顺的英文。",
        [("t1", "The"), ("t2", "man"), ("t3", "standing"), ("t4", "at"),
         ("t5", "the"), ("t6", "door"), ("t7", "is"), ("t8", "my"),
         ("t9", "uncle"), ("t10", "stands")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
        "站在门口的那个人是我叔叔。",
        "who stands → standing，作后置定语。", 3, "attributive"))

    # ---- apply：改写与独立主格（6）----
    out.append(transform(
        "IT-CR-17", "简化这个状语从句。",
        "When he was young, he liked swimming.", "保留 When，删掉 be 动词",
        ["When young, he liked swimming."],
        "be 动词直接省略，主语相同时一并删掉。", 4, "be_drop"))
    out.append(transform(
        "IT-CR-18", "简化这个状语从句。",
        "Because she was tired, she went to bed early.", "改成 -ing 短语",
        ["Being tired, she went to bed early."],
        "because 删掉，she was tired → Being tired。", 4, "active"))
    out.append(fill(
        "IT-CR-19", "用括号里的词填空。",
        "{{b1}} his homework, he went out to play.", "Having finished", "先完成",
        "先做完作业再出去玩，用 having done。", 3, "perfect"))
    out.append(choice(
        "IT-CR-20", "简化后应填入什么形式？", "___ in 1990, the bridge is still in use.",
        [("a", "Building"), ("b", "Built"), ("c", "To build"), ("d", "Build")], ["b"],
        "桥是被建造的，用过去分词。", 3, "passive"))
    out.append(choice(
        "IT-CR-21", "简化后应填入什么形式？", "___ the answer, he raised his hand.",
        [("a", "Knowing"), ("b", "Known"), ("c", "To know"), ("d", "Know")], ["a"],
        "he 主动知道答案，用 -ing。", 2, "active"))
    out.append(translate(
        "IT-CR-22", "翻译成英文，用分词短语开头。", "看到这个消息，她哭了起来。",
        ["Seeing the news, she burst into tears."],
        ["Seeing"], ["Saw"],
        "she 主动看到，用 Seeing。", 4, "active"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-CR-23", "简化后应填入什么形式？", "___ raining hard, we stayed at home.",
        [("a", "It being"), ("b", "Being"), ("c", "Been"), ("d", "It was")], ["a"],
        "从句主语 it 与主句主语 we 不同，要保留 it，构成独立主格。", 5, "absolute"))
    out.append(error_fix(
        "IT-CR-24", "句中有一处主语缺失，改正它。",
        "Being ill, the meeting was put off.", "Being", "He being",
        "病因是“他”，与主句主语 the meeting 不同，要保留 he。", 5, "absolute"))
    out.append(translate(
        "IT-CR-25", "翻译成英文，用 having done 开头。", "做完作业后，他出去玩了。",
        ["Having finished his homework, he went out to play."],
        ["Having finished"], ["Finished his homework"],
        "先完成作业，用 Having finished。", 4, "perfect"))
    out.append(fill(
        "IT-CR-26", "用括号里的词填空。",
        "The books {{b1}} by him are very popular.", "written", "be + 过去分词",
        "书是被写的，用过去分词。", 3, "passive"))
    out.append(choice(
        "IT-CR-27", "简化后应填入什么形式？", "___ from the moon, the earth looks like a blue ball.",
        [("a", "Seeing"), ("b", "Seen"), ("c", "To see"), ("d", "See")], ["b"],
        "地球是被看的，用 Seen。", 3, "passive"))
    out.append(error_fix(
        "IT-CR-28", "句中有一处悬垂分词，改正它。",
        "Having finished the work, the money was paid to him.",
        "the money was paid to him", "he received the money",
        "完成工作的是 he，主句主语必须能接住 having finished。", 5, "dangling"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-CR-1": ("teach", 1, "规则讲解：三条通则、having done、简化的边界", []),
        "L-CR-2": ("drill", 2, "主动与被动、完成式选择", ids[0:8]),
        "L-CR-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-CR-4": ("apply", 4, "改写与独立主格", ids[16:22]),
        "L-CR-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-CR-2", "L-CR-3", "L-CR-4"], "min_stars": 1,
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
        "code": "CLAUSE-REDUCTION-GENERAL",
        "title": "从句简化通则",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高一—高三",
        "category": "nonfinite",
        "summary": "删连接词与主语、be 省略、主动 -ing / 被动 -ed、having done、独立主格与简化边界。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-clause-reduction-general",
        "source_ref": "chapter-06",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-REDUCTION-GENERAL-LIVE",
            "title": "从句简化通则（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-clause-reduction-general（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-REDUCTION", "title": "Unit 16 从句简化：通则", "order": 16,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out",
                    default=str(Path(__file__).with_name("pack.clause_reduction_general.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
