"""生成「名词从句简化」语法点的完整 pack（1 点 / 5 关 / 28 题）。

1. that 从句 → 动名词短语（主语用所有格）：That he came late → His coming late；
2. 主句动词 + that 从句 → 动词 + 宾语 + to be / to do：I know that he is honest → I know him to be honest；
3. 边界：say 类动词、同位语从句不能这样简化；It is + adj + for sb + to do 的宾格。

    python3 build_noun_clause_reduction_pack.py --out ../pack.noun_clause_reduction.json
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

POINT_ID = "G-NOUN-CLAUSE-REDUCTION"
EK = "error_kind:noun_clause_reduction"

TEACH_CARDS = [
    {
        "title": "that 从句 → 动名词短语",
        "body_md": "名词从句简化最常见的一条路：**整句变成一个动名词短语**，可以当主语、宾语、表语。\n\n"
        "**规则**：that 删掉，从句的主语变成**所有格**（his / Tom's），动词变成 **-ing**。\n\n"
        "- **That he came late** made us worried.\n"
        "  → **His coming late** made us worried.\n"
        "- **That she passed the exam** surprised us.\n"
        "  → **Her passing the exam** surprised us.\n\n"
        "**几个细节**\n"
        "1. 主语是人称代词时用所有格：his / her / their / our；\n"
        "2. 否定把 not 放在动名词前：**His not coming** disappointed us.\n"
        "3. 从句主语是普通名词时可用普通格或所有格：Tom's coming / Tom coming（考试多用所有格）。",
        "examples": [
            {"en": "His coming late made us worried.", "zh": "他迟到让我们很担心。"},
            {"en": "Her passing the exam surprised us.", "zh": "她通过考试让我们很惊讶。"},
            {"en": "His not coming disappointed everyone.", "zh": "他没来让所有人失望。"},
        ],
        "pitfall": "不能用宾格当主语：~~Him coming late made us worried.~~ 要写 His。",
    },
    {
        "title": "动词 + that 从句 → 动词 + 宾语 + to be / to do",
        "body_md": "有些动词后面的 that 从句可以压成“**宾语 + to be / to do**”：\n\n"
        "- I **know** that he is honest. → I **know him to be** honest.\n"
        "- I **believe** that he is right. → I **believe him to be** right.\n"
        "- They **consider** that he is a good teacher. → They **consider him to be** a good teacher.\n"
        "- We **found** that the room was empty. → We **found the room to be** empty.\n\n"
        "**这个句型的关键**：原从句的主语变成主句动词的宾语（用**宾格** him，不是 he）。\n\n"
        "**not 的位置**：I believe him **not to be** right.（否定放在 to 前）\n\n"
        "**还有一类用 to do**：\n"
        "- She **ordered** that we should leave. → She **ordered us to leave**.",
        "examples": [
            {"en": "I know him to be honest.", "zh": "我知道他是诚实的。"},
            {"en": "I believe him to be right.", "zh": "我相信他是对的。"},
            {"en": "They consider him to be a good teacher.", "zh": "他们认为他是好老师。"},
        ],
        "pitfall": "say / tell 不能这样用：~~I said him to be tired.~~ 只能说 I said that he was tired.",
    },
    {
        "title": "不能简化的三种情况",
        "body_md": "名词从句简化有明确边界，踩到就只能保留从句：\n\n"
        "**1. say / tell 类动词**\n"
        "- I said that he was tired. ✔（不能变成 I said him to be tired）\n\n"
        "**2. 同位语从句**\n"
        "the fact / the news / the idea / the possibility **that** … 里的 that 是“内容说明”，"
        "不能删也不能改成动名词：\n"
        "- The fact **that he lied** surprised us. ✔\n"
        "- ~~The fact his lying surprised us.~~ ✘\n\n"
        "**3. 从句主语与主句无关、又不打算改成所有格时**，硬简化学会变得别扭。\n\n"
        "另外记住一个高频句型：**It is + 形容词 + for sb + to do**，sb 用**宾格**：\n"
        "- It is necessary **for us** to start now.",
        "examples": [
            {"en": "The fact that he lied surprised us.", "zh": "他撒谎这件事让我们惊讶。"},
            {"en": "I said that he was tired.", "zh": "我说过他累了。"},
            {"en": "It is necessary for us to start now.", "zh": "我们有必要现在开始。"},
        ],
        "pitfall": "同位语从句的 that 是“内容标记”，删掉句子就不通了。",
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

    # ---- drill 1：动名词化与 to be（8）----
    out.append(choice(
        "IT-NR-01", "选出正确的形式填空。", "___ late made his teacher angry.",
        [("a", "That he came"), ("b", "His coming"), ("c", "He came"), ("d", "Him coming")], ["b"],
        "that 从句简化：主语用所有格 + 动名词。", 2, "gerund_subject"))
    out.append(fill(
        "IT-NR-02", "用括号里的词填空。",
        "I know him {{b1}} honest.", "to be", "know sb to be",
        "know that he is → know him to be。", 2, "to_be"))
    out.append(choice(
        "IT-NR-03", "选出正确的形式填空。", "I believe him ___ right.",
        [("a", "be"), ("b", "to be"), ("c", "being"), ("d", "is")], ["b"],
        "believe sb to be + 形容词。", 2, "to_be"))
    out.append(fill(
        "IT-NR-04", "填入正确的所有格。",
        "{{b1}} coming late made us worried.", "His", "he 的所有格",
        "从句主语 he 简化后要用所有格 His。", 2, "gerund_subject"))
    out.append(choice(
        "IT-NR-05", "选出正确的形式填空。", "She insisted on ___ the bill.",
        [("a", "pay"), ("b", "paying"), ("c", "to pay"), ("d", "paid")], ["b"],
        "insist on + 动名词。", 2, "gerund_object"))
    out.append(choice(
        "IT-NR-06", "选出正确的形式填空。", "The fact ___ he lied surprised us.",
        [("a", "which"), ("b", "what"), ("c", "that"), ("d", "why")], ["c"],
        "同位语从句用 that，且不能删除。", 3, "appositive"))
    out.append(fill(
        "IT-NR-07", "用括号里的词填空。",
        "I suggest {{b1}} there by bus.", "going", "suggest + doing",
        "suggest 后面接动名词，不接不定式。", 2, "gerund_object"))
    out.append(choice(
        "IT-NR-08", "选出正确的形式填空。", "___ the exam made his parents happy.",
        [("a", "He passed"), ("b", "His passing"), ("c", "Him passing"), ("d", "That his passing")], ["b"],
        "That he passed → His passing。", 3, "gerund_subject"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-NR-09", "句中有一处格错误，改正它。",
        "He coming late made his teacher angry.", "He", "His",
        "动名词的逻辑主语用所有格。", 3, "gerund_subject"))
    out.append(error_fix(
        "IT-NR-10", "句中有一处格错误，改正它。",
        "I believe he to be right.", "he", "him",
        "简化后从句主语变成宾语，用宾格。", 3, "to_be"))
    out.append(error_fix(
        "IT-NR-11", "句中有一处动词形式错误，改正它。",
        "She insisted on to pay the bill.", "on to pay", "on paying",
        "介词 on 后面接动名词。", 3, "gerund_object"))
    out.append(error_fix(
        "IT-NR-12", "句中有一处动词形式错误，改正它。",
        "I suggest to go there by bus.", "to go", "going",
        "suggest 后接动名词。", 3, "gerund_object"))
    out.append(error_fix(
        "IT-NR-13", "句中有一处动词形式错误，改正它。",
        "His failed the exam surprised us.", "failed", "failing",
        "动名词作主语用 -ing。", 3, "gerund_subject"))

    out.append(build_sentence(
        "IT-NR-14", "把词块排成一句通顺的英文。",
        [("t1", "His"), ("t2", "coming"), ("t3", "late"), ("t4", "made"),
         ("t5", "us"), ("t6", "worried"), ("t7", "He")],
        ["t1", "t2", "t3", "t4", "t5", "t6"],
        "他迟到让我们很担心。",
        "That he came late → His coming late。", 3, "gerund_subject"))
    out.append(build_sentence(
        "IT-NR-15", "把词块排成一句通顺的英文。",
        [("t1", "I"), ("t2", "believe"), ("t3", "him"), ("t4", "to"),
         ("t5", "be"), ("t6", "right"), ("t7", "he")],
        ["t1", "t2", "t3", "t4", "t5", "t6"],
        "我相信他是对的。",
        "believe sb to be + 形容词。", 3, "to_be"))
    out.append(build_sentence(
        "IT-NR-16", "把词块排成一句通顺的英文。",
        [("t1", "I"), ("t2", "suggest"), ("t3", "going"), ("t4", "there"),
         ("t5", "by"), ("t6", "bus"), ("t7", "to go")],
        ["t1", "t2", "t3", "t4", "t5", "t6"],
        "我建议坐公交车去那里。",
        "suggest doing sth。", 3, "gerund_object"))

    # ---- apply：整句改写（6）----
    out.append(transform(
        "IT-NR-17", "简化这个主语从句。",
        "That he passed the exam surprised us.", "改成动名词短语作主语",
        ["His passing the exam surprised us."],
        "That he passed → His passing。", 4, "gerund_subject"))
    out.append(transform(
        "IT-NR-18", "简化这个宾语从句。",
        "I know that he is honest.", "改成 know sb to be",
        ["I know him to be honest."],
        "that he is → him to be。", 4, "to_be"))
    out.append(fill(
        "IT-NR-19", "填入正确的所有格。",
        "The teacher insisted on {{b1}} reading the text aloud.", "our", "we 的所有格",
        "insist on one's doing sth。", 4, "gerund_object"))
    out.append(choice(
        "IT-NR-20", "选出正确的形式填空。", "It is important ___ us to learn English well.",
        [("a", "of"), ("b", "for"), ("c", "to"), ("d", "with")], ["b"],
        "It is + 形容词 + for sb + to do。", 3, "for_to_do"))
    out.append(choice(
        "IT-NR-21", "选出正确的形式填空。", "The news ___ he won the prize is true.",
        [("a", "which"), ("b", "what"), ("c", "that"), ("d", "where")], ["c"],
        "同位语从句用 that，不能省略。", 3, "appositive"))
    out.append(translate(
        "IT-NR-22", "翻译成英文。", "他没能来使大家很失望。",
        ["His not coming disappointed everyone."],
        ["His not coming"], ["Him not coming"],
        "否定动名词：not 放在 -ing 前，主语用所有格。", 4, "negative"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-NR-23", "下面哪一句不能这样简化？", "选出不能用“动词 + 宾语 + to be”改写的一句。",
        [("a", "I know that he is honest."),
         ("b", "He said that he was tired."),
         ("c", "I believe that he is right."),
         ("d", "They consider that he is a good teacher.")], ["b"],
        "say 类动词不能接 sb to be，只能保留 that 从句。", 5, "boundary"))
    out.append(error_fix(
        "IT-NR-24", "句中有一处动词形式错误，改正它。",
        "His not come made us worried.", "not come", "not coming",
        "否定动名词用 not + -ing。", 4, "negative"))
    out.append(translate(
        "IT-NR-25", "翻译成英文，用动名词作宾语。", "我建议早点出发。",
        ["I suggest starting early."],
        ["suggest starting"], ["suggest to start"],
        "suggest 后面接动名词。", 4, "gerund_object"))
    out.append(fill(
        "IT-NR-26", "填入一个词。",
        "The possibility {{b1}} he will win is small.", "that", "同位语从句",
        "possibility 后面的同位语从句用 that 引导。", 4, "appositive"))
    out.append(choice(
        "IT-NR-27", "选出正确的形式填空。", "She insisted on ___ the truth.",
        [("a", "tell"), ("b", "telling"), ("c", "to tell"), ("d", "told")], ["b"],
        "insist on doing sth。", 3, "gerund_object"))
    out.append(error_fix(
        "IT-NR-28", "句中有一处格错误，改正它。",
        "It is necessary for we to start now.", "we", "us",
        "for 后面要用宾格。", 4, "for_to_do"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-NR-1": ("teach", 1, "规则讲解：动名词化、动词 + 宾语 + to be、简化的边界", []),
        "L-NR-2": ("drill", 2, "动名词主语与 to be 结构", ids[0:8]),
        "L-NR-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-NR-4": ("apply", 4, "整句改写与同位语从句", ids[16:22]),
        "L-NR-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-NR-2", "L-NR-3", "L-NR-4"], "min_stars": 1,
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
        "code": "NOUN-CLAUSE-REDUCTION",
        "title": "名词从句简化",
        "stage": "senior",
        "cefr": "B2",
        "grade": "高一—高三",
        "category": "nonfinite",
        "summary": "that 从句变动名词短语、know/believe sb to be、suggest/insist on doing、同位语从句的边界。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-noun-clause-reduction",
        "source_ref": "chapter-06",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-NOUN-CLAUSE-REDUCTION-LIVE",
            "title": "名词从句简化（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-noun-clause-reduction（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-NOUN-REDUCTION", "title": "Unit 18 从句简化：名词从句", "order": 18,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out",
                    default=str(Path(__file__).with_name("pack.noun_clause_reduction.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
