"""生成「名词从句」语法点的完整 pack（1 点 / 5 关 / 28 题）。

分工：这一点只做「一句话当名词用」——主语从句、宾语从句、表语从句、同位语从句，
核心考点是连接词选择（that / whether / if / 疑问词）与**从句内必须用陈述语序**。
定语从句（关系词作成分）留给 G-RELATIVE-CLAUSE，不在这里出题。

    python3 build_noun_clause_pack.py --out ../pack.noun_clause.live.json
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

POINT_ID = "G-NOUN-CLAUSE"
EK = "error_kind:noun_clause"

TEACH_CARDS = [
    {
        "title": "名词从句：把一整句话当一个名词",
        "body_md": "名词能站的位置，从句都能站：\n\n"
        "- **主语从句**：**That he passed the exam** surprised us.\n"
        "- **宾语从句**：I know **that he is right**.\n"
        "- **表语从句**：The question is **whether we should go**.\n"
        "- **同位语从句**：The news **that we won the game** excited us.\n\n"
        "连接词只有三类：\n\n"
        "1. **that**——陈述句变的，本身不作成分、没意义；\n"
        "2. **whether / if**——一般疑问句变的，意思是“是否”；\n"
        "3. **what / where / when / how / who…**——特殊疑问句变的，疑问词在从句里充当成分。",
        "examples": [
            {"en": "That he passed the exam surprised us.", "zh": "他通过考试这件事让我们很惊讶。"},
            {"en": "I know that he is right.", "zh": "我知道他是对的。"},
            {"en": "The question is whether we should go.", "zh": "问题是我们该不该去。"},
        ],
        "pitfall": "主语从句、同位语从句里的 that 不能省；只有宾语从句的 that 可以省。",
    },
    {
        "title": "从句里必须是陈述语序",
        "body_md": "疑问句变从句时，**只搬连接词，不倒装**：\n\n"
        "- Where does he live? → I don't know **where he lives**.\n"
        "- What is his name? → Tell me **what his name is**.\n"
        "- How can I get there? → Can you tell me **how I can get there**?\n\n"
        "常见错误就是把主句的疑问语序带进从句：~~I don't know where does he live.~~\n\n"
        "另外三个硬规则：\n\n"
        "- **whether … or not** 只能用 whether，不能用 if；\n"
        "- 介词后、句首主语位置也只能用 whether；\n"
        "- 从句作主语太长时用 it 作形式主语：**It** is important **that we learn English well**.",
        "examples": [
            {"en": "I don't know where he lives.", "zh": "我不知道他住在哪儿。"},
            {"en": "I don't know whether he will come or not.", "zh": "我不知道他是否会来。"},
            {"en": "It is important that we learn English well.", "zh": "我们把英语学好很重要。"},
        ],
        "pitfall": "whether 和 if 不是处处能换：句首、介词后、与 or not 连用时只能用 whether。",
    },
    {
        "title": "同位语从句 vs 定语从句：看 that 作不作成分",
        "body_md": "两个句子长得一样，判断只看一点：**that 在从句里有没有充当成分**。\n\n"
        "- 同位语从句：that 不作成分，只起连接作用，说明前面名词的**内容**\n"
        "  The news **that we won the game** excited us.（that 后面 we won the game 已完整）\n"
        "- 定语从句：that 作主语或宾语，修饰前面名词\n"
        "  The news **that he told me** was false.（that 作 told 的宾语）\n\n"
        "常带同位语从句的名词：news / fact / idea / hope / belief / doubt / promise / message。\n"
        "一个快速判断：把 that 去掉，句子仍完整 → 同位语从句；缺成分 → 定语从句。",
        "examples": [
            {"en": "The news that we won the game excited us.", "zh": "我们赢了比赛这个消息让我们很兴奋。"},
            {"en": "The news that he told me was false.", "zh": "他告诉我的那个消息是假的。"},
            {"en": "I have no idea whether he will come.", "zh": "我不知道他会不会来。"},
        ],
        "pitfall": "同位语从句的 that 不能换成 which；能换成 which 的一定是定语从句。",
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

    # ---- drill 1：连接词选择（8）----
    out.append(choice(
        "IT-NC-01", "选出正确的连接词填空。", "___ he will come is not sure.",
        [("a", "Whether"), ("b", "If"), ("c", "That"), ("d", "What")], ["a"],
        "从句在句首作主语时只能用 whether，不能用 if。", 2, "whether_at_head"))
    out.append(choice(
        "IT-NC-02", "选出正确的连接词填空。", "I don't know ___ he will come or not.",
        [("a", "if"), ("b", "whether"), ("c", "that"), ("d", "what")], ["b"],
        "与 or not 连用时只能用 whether。", 2, "whether_or_not"))
    out.append(fill(
        "IT-NC-03", "用合适的连接词填空。",
        "I think {{b1}} she is right.", "that", "陈述句变宾语从句",
        "陈述句变宾语从句用 that，口语中可省略。", 1, "that_object"))
    out.append(choice(
        "IT-NC-04", "选出正确的连接词填空。", "The question is ___ we can finish it on time.",
        [("a", "that"), ("b", "whether"), ("c", "what"), ("d", "which")], ["b"],
        "表语从句表示“是否”，用 whether；that 不表示疑问。", 2, "whether_predicative"))
    out.append(fill(
        "IT-NC-05", "用合适的连接词填空。",
        "Do you know {{b1}} he lives?", "where", "问地点",
        "问地点用 where，注意从句内用陈述语序 he lives。", 2, "wh_word"))
    out.append(choice(
        "IT-NC-06", "选出正确的连接词填空。", "___ she said made us happy.",
        [("a", "That"), ("b", "What"), ("c", "Which"), ("d", "Whether")], ["b"],
        "said 后缺宾语，用 what 既作连接词又作 said 的宾语。", 2, "what_subject"))
    out.append(choice(
        "IT-NC-07", "选出正确的连接词填空。", "It is said ___ the film is wonderful.",
        [("a", "what"), ("b", "whether"), ("c", "that"), ("d", "which")], ["c"],
        "It is said that… 是固定句型，that 引导主语从句。", 2, "that_it_subject"))
    out.append(fill(
        "IT-NC-08", "用合适的连接词填空。",
        "The reason is {{b1}} he was ill.", "that", "说明原因的内容",
        "表语从句陈述一件事，用 that。", 2, "that_predicative"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-NC-09", "句中有一处语序错误，改正它。", "I wonder what time is it now.",
        "is it", "it is",
        "宾语从句要用陈述语序：what time it is。", 2, "word_order"))
    out.append(error_fix(
        "IT-NC-10", "句中有一处连接词错误，改正它。",
        "He asked me if I had finished the work or not.",
        "if", "whether",
        "与 or not 连用时只能用 whether。", 3, "whether_or_not"))
    out.append(error_fix(
        "IT-NC-11", "句中有一处连接词错误，改正它。", "The question is that we should go.",
        "that", "whether",
        "句意是“该不该去”，表语从句用 whether。", 3, "whether_predicative"))
    out.append(error_fix(
        "IT-NC-12", "句中有一处连接词错误，改正它。",
        "It is a pity what you missed the train.",
        "what", "that",
        "从句成分完整，只缺连接词，用 that；what 必须充当成分。", 3, "that_it_subject"))
    out.append(error_fix(
        "IT-NC-13", "句中有一处连接词错误，改正它。", "I don't understand that he means.",
        "that", "what",
        "means 后缺宾语，用 what 作宾语。", 3, "what_object"))

    out.append(build_sentence(
        "IT-NC-14", "把词块排成一句通顺的英文。",
        [("t1", "said"), ("t2", "is"), ("t3", "What"), ("t4", "he"),
         ("t5", "true"), ("t6", "that")],
        ["t3", "t4", "t1", "t2", "t5"],
        "他说的话是真的。",
        "what 引导主语从句并在从句里作 said 的宾语。", 2, "what_subject"))
    out.append(build_sentence(
        "IT-NC-15", "把词块排成一句通顺的英文。",
        [("t1", "know"), ("t2", "whether"), ("t3", "I"), ("t4", "don't"),
         ("t5", "come"), ("t6", "he"), ("t7", "will"), ("t8", "does")],
        ["t3", "t4", "t1", "t2", "t6", "t7", "t5"],
        "我不知道他是否会来。",
        "whether 引导宾语从句，从句用陈述语序；does 是干扰项。", 3, "whether_object"))
    out.append(build_sentence(
        "IT-NC-16", "把词块排成一句通顺的英文。",
        [("t1", "news"), ("t2", "we"), ("t3", "The"), ("t4", "that"),
         ("t5", "won"), ("t6", "game"), ("t7", "the"), ("t8", "which")],
        ["t3", "t1", "t4", "t2", "t5", "t7", "t6"],
        "我们赢了比赛这个消息……（同位语从句）",
        "news 后接同位语从句用 that，不用 which。", 4, "appositive"))

    # ---- apply：合并、形式主语与同位语（6）----
    out.append(transform(
        "IT-NC-17", "把两个句子合并成含宾语从句的一句。",
        "Where does he live? I don't know.", "用 I don't know 作主句合并",
        ["I don't know where he lives."],
        "疑问句变宾语从句：去掉 does，动词还原 lives，用陈述语序。", 3, "word_order"))
    out.append(transform(
        "IT-NC-18", "用 it 作形式主语改写句子。",
        "That she passed the exam surprised us.", "用 it 作形式主语",
        ["It surprised us that she passed the exam."],
        "主语从句后置，用 it 占主语位置。", 4, "it_subject"))
    out.append(fill(
        "IT-NC-19", "用合适的连接词填空。",
        "It is important {{b1}} we should learn English well.", "that", "陈述一件事",
        "It is + adj. + that 从句，用 that。", 3, "it_subject"))
    out.append(fill(
        "IT-NC-20", "用合适的连接词填空。",
        "I have no idea {{b1}} he will come.", "whether", "表示“是否”",
        "idea 后接同位语从句，表示“是否”用 whether。", 4, "appositive"))
    out.append(choice(
        "IT-NC-21", "选出正确的连接词填空。", "The idea ___ we can travel by plane is exciting.",
        [("a", "which"), ("b", "that"), ("c", "what"), ("d", "whether")], ["b"],
        "同位语从句说明 idea 的内容，用 that，不能用 which。", 4, "appositive"))
    out.append(transform(
        "IT-NC-22", "把两个句子合并成含主语从句的一句。",
        "He is honest. It is known to us all.", "用 That 引导主语从句合并",
        ["That he is honest is known to us all.",
         "It is known to us all that he is honest."],
        "陈述句变主语从句加 that；也可用 it 作形式主语。", 4, "that_subject"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-NC-23", "选出正确的连接词填空。", "___ we need most is more time.",
        [("a", "That"), ("b", "What"), ("c", "Which"), ("d", "It")], ["b"],
        "need 后缺宾语，用 what 引导主语从句。", 4, "what_subject"))
    out.append(choice(
        "IT-NC-24", "选出正确的连接词填空。", "I doubt ___ he can finish the work on time.",
        [("a", "that"), ("b", "whether"), ("c", "what"), ("d", "which")], ["b"],
        "doubt 后表示“怀疑是否”，用 whether。", 4, "whether_object"))
    out.append(error_fix(
        "IT-NC-25", "句中有一处语序错误，改正它。",
        "Can you tell me how can I get to the station?",
        "can I", "I can",
        "宾语从句用陈述语序：how I can get to the station。", 5, "word_order"))
    out.append(translate(
        "IT-NC-26", "翻译成英文，用宾语从句。", "我不知道他明天是否会来。",
        ["I don't know whether he will come tomorrow.",
         "I don't know if he will come tomorrow."],
        ["whether"], ["will he"],
        "whether/if 引导宾语从句，从句用陈述语序 he will come。", 4, "whether_object"))
    out.append(translate(
        "IT-NC-27", "翻译成英文，用主语从句。", "他所说的话很重要。",
        ["What he said is very important."],
        ["What", "said"], ["That he"],
        "said 缺宾语，用 what 引导主语从句。", 4, "what_subject"))
    out.append(choice(
        "IT-NC-28", "选出正确的连接词填空。", "It is still unknown ___ he will join us.",
        [("a", "that"), ("b", "whether"), ("c", "what"), ("d", "which")], ["b"],
        "unknown 表示“是否”不确定，用 whether 引导主语从句。", 5, "whether_subject"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-NC-1": ("teach", 1, "规则讲解：四种位置、陈述语序、同位语辨析", []),
        "L-NC-2": ("drill", 2, "连接词选择：that / whether / 疑问词", ids[0:8]),
        "L-NC-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-NC-4": ("apply", 4, "句子合并、形式主语与同位语从句", ids[16:22]),
        "L-NC-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-NC-2", "L-NC-3", "L-NC-4"], "min_stars": 1,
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
        "code": "NOUN-CLAUSE",
        "title": "名词从句",
        "stage": "senior",
        "cefr": "B1",
        "grade": "九年级—高一",
        "category": "clause",
        "summary": "主语/宾语/表语/同位语从句，连接词 that / whether / 疑问词，从句内陈述语序。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-noun-clause",
        "source_ref": "chapter-12",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-NOUN-CLAUSE-LIVE",
            "title": "名词从句（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-noun-clause（chapter-12）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-NOUN-CLAUSE", "title": "Unit 8 从句：名词从句", "order": 8,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.noun_clause.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
