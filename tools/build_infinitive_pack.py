"""生成「不定式」语法点的完整 pack（1 点 / 5 关 / 28 题）。

考点边界：只做 to do 本身（形式、否定、六大功能、高频搭配、省略 to 的使役结构），
不掺动名词辨析——那是 G-GERUND 的内容，混在一起会把两个点的题目做成同一批。

    python3 build_infinitive_pack.py --out ../pack.infinitive.live.json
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

POINT_ID = "G-INFINITIVE"
EK = "error_kind:infinitive"

TEACH_CARDS = [
    {
        "title": "形式只有一种：to + 动词原形",
        "body_md": "不定式由 `to + 动词原形` 构成，**没有人称和数的变化**：\n\n"
        "to go / to be / to have done（完成式）/ to be doing（进行式）\n\n"
        "否定式把 not 放在 to 前面：**not to go**，不能说 to not go。\n\n"
        "疑问词可以和不定式连用，构成一个名词性短语：how to do it / what to say / where to go。",
        "examples": [
            {"en": "She decided not to take the job.", "zh": "她决定不接受这份工作。"},
            {"en": "I don't know what to do.", "zh": "我不知道该怎么办。"},
        ],
        "pitfall": "to not do 是最常见的语序错误；否定词必须放在 to 之前。",
    },
    {
        "title": "不定式在句子里能当六种成分",
        "body_md": "1. **主语**：To learn English is important.（常用 it 作形式主语：It is important to learn English.）\n"
        "2. **宾语**：I want to go home.\n"
        "3. **宾语补足语**：My mother asked me to clean the room.\n"
        "4. **定语**：I have something to tell you.（放在名词后）\n"
        "5. **状语**：He got up early to catch the bus.（表目的）\n"
        "6. **表语**：My job is to teach English.\n\n"
        "注意第 1 种：主语太长时，用 it 占位，真正的主语移到后面，这是 K12 最常考的改写。",
        "examples": [
            {"en": "It is important to learn English.", "zh": "学英语很重要。"},
            {"en": "I have something to tell you.", "zh": "我有事要告诉你。"},
            {"en": "He got up early to catch the bus.", "zh": "他早起是为了赶公交车。"},
        ],
        "pitfall": "something to tell you 里 to tell 修饰 something，不是宾语；判断成分先看它前面是不是名词。",
    },
    {
        "title": "什么时候省略 to",
        "body_md": "使役动词和感官动词后面接**不带 to 的不定式**：\n\n"
        "- make / let / have + sb + do：The teacher made us read the text.\n"
        "- see / hear / watch + sb + do：I saw him leave.\n\n"
        "变成被动语态时，to 要还原：He was made to clean the room.\n\n"
        "另外两个固定说法也不带 to：Why not ask the teacher? / You had better go now.",
        "examples": [
            {"en": "The teacher made us read the text.", "zh": "老师让我们读课文。"},
            {"en": "He was made to clean the room.", "zh": "他被要求打扫房间。"},
            {"en": "Why not ask the teacher?", "zh": "为什么不问老师呢？"},
        ],
        "pitfall": "主动句 make sb do 不带 to，被动句 be made to do 必须带 to，这是改错题高频点。",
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

    # ---- drill 1：认形式与成分（8）----
    out.append(choice(
        "IT-INF-01", "选出正确的形式填空。", "I want ___ home now.",
        [("a", "to go"), ("b", "go"), ("c", "going"), ("d", "gone")], ["a"],
        "want 后接不定式作宾语：want to go。", 1, "object_infinitive"))
    out.append(choice(
        "IT-INF-02", "选出正确的形式填空。", "It is important ___ English every day.",
        [("a", "learn"), ("b", "to learn"), ("c", "learning"), ("d", "learned")], ["b"],
        "it 是形式主语，真正的主语是不定式 to learn English。", 2, "subject_infinitive"))
    out.append(choice(
        "IT-INF-03", "选出正确的形式填空。", "My mother asked me ___ the room.",
        [("a", "clean"), ("b", "to clean"), ("c", "cleaning"), ("d", "cleaned")], ["b"],
        "ask sb to do sth，不定式作宾语补足语。", 2, "object_complement"))
    out.append(choice(
        "IT-INF-04", "选出正确的形式填空。", "The teacher made us ___ the text.",
        [("a", "read"), ("b", "to read"), ("c", "reading"), ("d", "reads")], ["a"],
        "make sb do sth 省略 to，用动词原形 read。", 3, "bare_infinitive"))
    out.append(choice(
        "IT-INF-05", "选出正确的形式填空。", "I have something ___ you.",
        [("a", "tell"), ("b", "to tell"), ("c", "telling"), ("d", "told")], ["b"],
        "不定式修饰 something，作定语，放在名词后：something to tell you。", 3, "attributive"))

    out.append(fill(
        "IT-INF-06", "用括号里词的正确形式填空。",
        "She decided {{b1}} the job.", "to take", "take",
        "decide 后接不定式作宾语：decide to do。", 2, "object_infinitive"))
    out.append(fill(
        "IT-INF-07", "用括号里词的正确形式填空。",
        "It's time {{b1}} lunch.", "to have", "have",
        "It's time to do sth 是固定说法。", 1, "fixed_pattern"))
    out.append(fill(
        "IT-INF-08", "用括号里词的正确形式填空。",
        "He doesn't know how {{b1}} the machine.", "to use", "use",
        "疑问词 how 后接不定式，构成名词性短语 how to use。", 3, "wh_infinitive"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-INF-09", "句中有一处结构错误，改正它。", "I want go home now.",
        "go", "to go",
        "want 后必须接不定式：want to go。", 1, "object_infinitive"))
    out.append(error_fix(
        "IT-INF-10", "句中有一处语序错误，改正它。", "She decided to not take the job.",
        "to not", "not to",
        "不定式的否定式是 not to do，not 放在 to 前面。", 3, "negative_infinitive"))
    out.append(error_fix(
        "IT-INF-11", "句中有一处结构错误，改正它。", "The teacher made us to read the text.",
        "to read", "read",
        "make sb do sth 省略 to，用原形 read。", 2, "bare_infinitive"))
    out.append(error_fix(
        "IT-INF-12", "句中有一处结构错误，改正它。", "I have something to eating.",
        "to eating", "to eat",
        "不定式后必须跟动词原形：to eat。", 2, "attributive"))
    out.append(error_fix(
        "IT-INF-13", "句中有一处结构错误，改正它。", "He asked me don't be late.",
        "don't be", "not to be",
        "ask sb not to do sth，用不定式的否定式。", 4, "negative_infinitive"))

    out.append(build_sentence(
        "IT-INF-14", "把词块排成一句通顺的英文。",
        [("t1", "want"), ("t2", "to"), ("t3", "I"), ("t4", "go"),
         ("t5", "home"), ("t6", "going")],
        ["t3", "t1", "t2", "t4", "t5"],
        "我想回家。",
        "want to do；going 是干扰项。", 1, "object_infinitive"))
    out.append(build_sentence(
        "IT-INF-15", "把词块排成一句通顺的英文。",
        [("t1", "is"), ("t2", "important"), ("t3", "It"), ("t4", "to"),
         ("t5", "learn"), ("t6", "English"), ("t7", "learning")],
        ["t3", "t1", "t2", "t4", "t5", "t6"],
        "学英语很重要。",
        "It 作形式主语，真正主语是 to learn English；learning 是干扰项。", 2, "subject_infinitive"))
    out.append(build_sentence(
        "IT-INF-16", "把词块排成一句通顺的英文。",
        [("t1", "asked"), ("t2", "me"), ("t3", "My"), ("t4", "to"),
         ("t5", "mother"), ("t6", "clean"), ("t7", "the"), ("t8", "room"),
         ("t9", "cleaning")],
        ["t3", "t5", "t1", "t2", "t4", "t6", "t7", "t8"],
        "我妈妈让我打扫房间。",
        "ask sb to do sth；cleaning 是干扰项。", 3, "object_complement"))

    # ---- apply：搭配与省略 to（6）----
    out.append(fill(
        "IT-INF-17", "用括号里词的正确形式填空。",
        "He hopes {{b1}} you soon.", "to see", "see",
        "hope 后接不定式：hope to do。", 2, "object_infinitive"))
    out.append(fill(
        "IT-INF-18", "用括号里词的正确形式填空。",
        "Let's {{b1}} swimming this afternoon.", "go", "go",
        "let's do sth 省略 to，用原形 go。", 1, "bare_infinitive"))
    out.append(fill(
        "IT-INF-19", "用括号里词的正确形式填空。",
        "Why not {{b1}} the teacher?", "ask", "ask",
        "Why not do sth? 是固定说法，不带 to。", 2, "bare_infinitive"))
    out.append(fill(
        "IT-INF-20", "用括号里词的正确形式填空。",
        "She is old enough {{b1}} a car.", "to drive", "drive",
        "enough to do sth，不定式作结果状语。", 3, "adverbial"))

    out.append(transform(
        "IT-INF-21", "改写句子，句意不变。", "To learn English is important.",
        "用 it 作形式主语改写",
        ["It is important to learn English."],
        "主语太长时用 it 占位，把不定式移到句末。", 3, "subject_infinitive"))
    out.append(transform(
        "IT-INF-22", "改写句子，句意不变。", "I don't know what I should do.",
        "用“疑问词 + 不定式”改写",
        ["I don't know what to do."],
        "what I should do 可简化为 what to do。", 5, "wh_infinitive"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-INF-23", "选出正确的形式填空。",
        "The best way ___ English is to practise every day.",
        [("a", "learn"), ("b", "to learn"), ("c", "learning"), ("d", "learned")], ["b"],
        "不定式修饰 the best way 作定语：the best way to learn English。", 5, "attributive"))
    out.append(choice(
        "IT-INF-24", "选出正确的形式填空。", "Would you like ___ with us?",
        [("a", "to go"), ("b", "go"), ("c", "going"), ("d", "went")], ["a"],
        "would like to do sth，用不定式。", 2, "fixed_pattern"))
    out.append(choice(
        "IT-INF-25", "选出正确的形式填空。", "He was made ___ the room by his mother.",
        [("a", "clean"), ("b", "to clean"), ("c", "cleaning"), ("d", "cleaned")], ["b"],
        "make 变被动后 to 要还原：be made to do sth。", 5, "passive_infinitive"))
    out.append(error_fix(
        "IT-INF-26", "句中有一处语序错误，改正它。", "He decided to not go there.",
        "to not", "not to",
        "不定式否定式是 not to do。", 4, "negative_infinitive"))
    out.append(translate(
        "IT-INF-27", "翻译成英文，注意不定式。", "我有很多作业要做。",
        ["I have a lot of homework to do.", "I have much homework to do."],
        ["to", "do"], [],
        "homework 后接不定式作定语：homework to do。", 4, "attributive"))
    out.append(translate(
        "IT-INF-28", "翻译成英文，用 it 作形式主语。", "学英语很重要。",
        ["It is important to learn English."],
        ["to", "learn"], [],
        "It is + 形容词 + to do sth 句型。", 4, "subject_infinitive"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-INF-1": ("teach", 1, "规则讲解：形式、六大成分、省略 to", []),
        "L-INF-2": ("drill", 2, "认形式与成分", ids[0:8]),
        "L-INF-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-INF-4": ("apply", 4, "高频搭配与改写", ids[16:22]),
        "L-INF-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-INF-2", "L-INF-3", "L-INF-4"], "min_stars": 1,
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
        "code": "INF-TO-DO",
        "title": "不定词短语（不定式）",
        "stage": "senior",
        "cefr": "B1",
        "grade": "八年级下—九年级",
        "category": "nonfinite",
        "summary": "to do 的形式、六大成分、高频搭配与省略 to 的使役结构。",
        # 教学上依赖「基本句型」（宾补/定语要先认得），但该点可能在另一个包里；
        # 校验器不允许跨包前置，所以这里不写死，解锁顺序交给 units 的路径顺序表达。
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-infinitive",
        "source_ref": "chapter-04",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-INFINITIVE-LIVE",
            "title": "不定式（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-infinitive（chapter-05）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-INFINITIVE", "title": "Unit 6 非谓语：不定式", "order": 6,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.infinitive.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
