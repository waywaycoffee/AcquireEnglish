"""生成「主谓一致」语法点的完整 pack（1 点 / 4 关 / 28 题）。

为什么单独一个生成脚本：错句的 error_span 必须和 sentence 精确对齐，手写 JSON 很容易算错一位，
前端高亮就会错位。这里统一用 `find()` 反算区间并断言唯一命中。

运行：

    python3 build_agreement_pack.py            # 写 pack.agreement.live.json
    python3 build_agreement_pack.py --stdout   # 只打印统计

题量与分布（对齐多邻国一个单元 25–30 题的节奏）：

| 关卡 | 题量 | 题型 |
|---|---|---|
| drill 1 认一致 | 8 | choice 5 + fill_blank 3 |
| drill 2 改错与拼句 | 8 | error_fix 5 + sentence_build 3 |
| apply 变形 | 6 | transform 4 + fill_blank 2 |
| boss 综合 | 6 | choice 3 + error_fix 1 + translate 2 |
"""
from __future__ import annotations

import argparse
import json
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

POINT_ID = "G-SUBJECT-VERB-AGREEMENT"
EK = "error_kind:subject_verb_agreement"

TEACH_CARDS = [
    {
        "title": "谓语跟着主语变",
        "body_md": "主谓一致的核心只有一句：谓语的单复数由**主语的中心词**决定。\n\n"
        "主语是第三人称单数（he / she / it / 单个的人或物），一般现在时动词加 -s 或 -es；"
        "其余人称用原形。特殊形式：be 用 am / is / are，have 变 has。\n\n"
        "判断顺序建议：先找主语中心词，再看主语是不是单数，最后才动词变形。不要先看动词。",
        "examples": [
            {"en": "My father works in a hospital.", "zh": "我爸爸在医院工作。"},
            {"en": "The students read English every morning.", "zh": "学生们每天早上读英语。"},
            {"en": "She has two brothers.", "zh": "她有两个兄弟。"},
        ],
        "pitfall": "中文没有动词变位，学生容易只凭语感。写句子前先圈出主语，能消掉一半错误。",
    },
    {
        "title": "主语到底算一个还是多个",
        "body_md": "名词主语要看中心词，不看修饰语：`the students` 是复数，`the student` 是单数。\n\n"
        "四种高频判定：\n\n"
        "1. **and 并列** → 复数：Tom and his brother are…\n"
        "2. **everyone / each / every / everybody** → 单数：Everyone knows…\n"
        "3. **the number of + 复数名词** → 单数：The number of students is…；而 `a number of` 是复数\n"
        "4. **neither A nor B / either A or B** → 就近原则，看离动词最近的那个\n\n"
        "另外：`news`、`maths` 形式像复数，其实当单数用。",
        "examples": [
            {"en": "Tom and his brother play football after school.", "zh": "汤姆和他哥哥放学后踢球。"},
            {"en": "Everyone in our class takes the school bus.", "zh": "我们班每个人都坐校车。"},
            {"en": "Neither Tom nor his friends are interested in the film.", "zh": "汤姆和他的朋友们对这部电影都不感兴趣。"},
        ],
        "pitfall": "看到名词带 -s 就当复数、看到 and 就当复数，是两个最常见的过度概括。",
    },
    {
        "title": "疑问句和否定句里，-s 只出现一次",
        "body_md": "do / does 是「人称助动词」：主语单数第三人称用 does，其余用 do。\n\n"
        "关键规则：**助动词已经承担了 -s，后面的实义动词必须回到原形。**\n\n"
        "- 对：Does Tom go to school by bus?\n"
        "- 错：Does Tom goes to school by bus?\n"
        "- 对：My brother doesn't like carrots.\n"
        "- 错：My brother don't likes carrots.\n\n"
        "否定句同理：don't / doesn't 后面永远跟原形。",
        "examples": [
            {"en": "Does your sister go to school by bike?", "zh": "你妹妹骑自行车上学吗？"},
            {"en": "My parents don't work in a bank.", "zh": "我父母不在银行工作。"},
        ],
        "pitfall": "「Does + 主语 + 动词」里再给动词加 -s，是改错题最高频的一类。",
    },
]


def choice(iid: str, stem: str, sentence: str, options: list[tuple[str, str]],
           correct: list[str], explanation: str, difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "choice", "difficulty": difficulty,
        "stem": stem,
        "payload": {
            "sentence": sentence,
            "options": [{"id": oid, "text": text} for oid, text in options],
            "correct_option_ids": correct,
        },
        "explanation": explanation,
        "tags": [EK, tag],
    }


def fill(iid: str, stem: str, template: str, blank_id: str, answer: str,
         accept: list[str] | None, cue: str, explanation: str,
         difficulty: int, tag: str) -> dict:
    blank = {"id": blank_id, "answer": answer}
    if accept:
        blank["accept"] = accept
    if cue:
        blank["cue"] = cue
    return {
        "id": iid, "point_id": POINT_ID, "type": "fill_blank", "difficulty": difficulty,
        "stem": stem,
        "payload": {"template": template, "blanks": [blank]},
        "explanation": explanation,
        "tags": [EK, tag],
    }


def error_fix(iid: str, stem: str, sentence: str, wrong: str, correct: str,
              explanation: str, difficulty: int, tag: str) -> dict:
    start = sentence.find(wrong)
    assert start >= 0, f"{iid}: 找不到错误片段 {wrong}"
    assert sentence.find(wrong, start + 1) == -1, f"{iid}: 错误片段不唯一 {wrong}"
    return {
        "id": iid, "point_id": POINT_ID, "type": "error_fix", "difficulty": difficulty,
        "stem": stem,
        "payload": {
            "sentence": sentence,
            "error_span": [start, start + len(wrong)],
            "correct": correct,
        },
        "explanation": explanation,
        "tags": [EK, tag],
    }


def build_sentence(iid: str, stem: str, pairs: list[tuple[str, str]],
                   answer_ids: list[str], zh: str, explanation: str,
                   difficulty: int, tag: str) -> dict:
    tokens = [{"id": tid, "text": text} for tid, text in pairs]
    return {
        "id": iid, "point_id": POINT_ID, "type": "sentence_build", "difficulty": difficulty,
        "stem": stem,
        "payload": {"tokens": tokens, "answers": [answer_ids], "zh": zh},
        "explanation": explanation,
        "tags": [EK, tag],
    }


def transform(iid: str, stem: str, source: str, instruction: str,
              answers: list[str], explanation: str, difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "transform", "difficulty": difficulty,
        "stem": stem,
        "payload": {"source": source, "instruction": instruction, "answers": answers},
        "explanation": explanation,
        "tags": [EK, tag],
    }


def translate(iid: str, stem: str, zh: str, answers: list[str], required: list[str],
              explanation: str, difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "translate", "difficulty": difficulty,
        "stem": stem,
        "payload": {"zh": zh, "answers": answers, "required_tokens": required},
        "explanation": explanation,
        "tags": [EK, tag],
    }


def items() -> list[dict]:
    out: list[dict] = []

    # ---- drill 1：认出正确形式（8）----
    out.append(choice(
        "IT-SVA-01", "选正确的形式填空。", "My father ___ in a hospital.",
        [("a", "work"), ("b", "works"), ("c", "working"), ("d", "worked")], ["b"],
        "主语 my father 是单数第三人称，一般现在时动词加 -s：works。", 1, "3sg"))
    out.append(choice(
        "IT-SVA-02", "选正确的形式填空。", "The students ___ English every morning.",
        [("a", "read"), ("b", "reads"), ("c", "reading"), ("d", "readed")], ["a"],
        "中心词 students 是复数，动词用原形 read。", 1, "plural_subject"))
    out.append(choice(
        "IT-SVA-03", "选正确的形式填空。", "Tom and his brother ___ football after school.",
        [("a", "plays"), ("b", "play"), ("c", "playing"), ("d", "played")], ["b"],
        "and 连接两个主语，整体是复数，用 play。", 2, "compound_subject"))
    out.append(choice(
        "IT-SVA-04", "选正确的形式填空。", "Everyone in our class ___ the school bus.",
        [("a", "take"), ("b", "takes"), ("c", "taking"), ("d", "took")], ["b"],
        "everyone 视为单数，即使后面有 in our class 也不改变：takes。", 3, "indefinite_pronoun"))
    out.append(choice(
        "IT-SVA-05", "选正确的形式填空。", "Lily ___ the bus to school every day.",
        [("a", "takes"), ("b", "take"), ("c", "taking"), ("d", "took")], ["a"],
        "Lily 是单个人名，按第三人称单数处理：takes。", 1, "3sg"))

    out.append(fill(
        "IT-SVA-06", "用括号里的词的正确形式填空。", "My mother {{b1}} up at six every morning.",
        "b1", "gets", None, "get",
        "my mother 是单数第三人称，get 变 gets。", 1, "3sg"))
    out.append(fill(
        "IT-SVA-07", "用括号里的词的正确形式填空。", "The children {{b1}} TV after dinner.",
        "b1", "watch", None, "watch",
        "children 是 child 的复数，动词用原形 watch。", 2, "irregular_plural"))
    out.append(fill(
        "IT-SVA-08", "用括号里的词的正确形式填空。", "Does your sister {{b1}} to school by bike?",
        "b1", "go", None, "go",
        "does 已经承担第三人称单数，实义动词回原形：go。", 3, "question_inversion"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-SVA-09", "句中有一处主谓一致错误，改正它。", "My brother don't like carrots.",
        "don't", "doesn't",
        "主语 my brother 是单数第三人称，否定用 doesn't。", 2, "negation_aux"))
    out.append(error_fix(
        "IT-SVA-10", "句中有一处主谓一致错误，改正它。", "Tom and his brother goes to the same school.",
        "goes", "go",
        "and 并列两个主语 → 复数，goes 改 go。", 3, "compound_subject"))
    out.append(error_fix(
        "IT-SVA-11", "句中有一处主谓一致错误，改正它。", "She have a new bike.",
        "have", "has",
        "she 是第三人称单数，have 变 has。", 1, "have_has"))
    out.append(error_fix(
        "IT-SVA-12", "句中有一处主谓一致错误，改正它。", "My parents works in a bank.",
        "works", "work",
        "中心词 parents 是复数，动词用原形 work。", 2, "plural_subject"))
    out.append(error_fix(
        "IT-SVA-13", "句中有一处主谓一致错误，改正它。", "Every student need a notebook.",
        "need", "needs",
        "every + 单数名词作主语视为单数：needs。", 3, "every_noun"))

    out.append(build_sentence(
        "IT-SVA-14", "把词块排成一句通顺的英文。",
        [("t1", "works"), ("t2", "every"), ("t3", "My"), ("t4", "in"),
         ("t5", "father"), ("t6", "day"), ("t7", "a"), ("t8", "hospital"),
         ("t9", "work")],
        ["t3", "t5", "t1", "t4", "t7", "t8", "t2", "t6"],
        "我爸爸每天在医院工作。",
        "主语 My father 单数 → works；work 是干扰项。", 2, "3sg"))
    out.append(build_sentence(
        "IT-SVA-15", "把词块排成一句通顺的英文。",
        [("t1", "play"), ("t2", "The"), ("t3", "after"), ("t4", "games"),
         ("t5", "children"), ("t6", "plays"), ("t7", "school")],
        ["t2", "t5", "t1", "t4", "t3", "t7"],
        "孩子们放学后玩游戏。",
        "children 是复数，用 play；plays 是干扰项。", 2, "irregular_plural"))
    out.append(build_sentence(
        "IT-SVA-16", "把词块排成一句语序正确的问句。",
        [("t1", "Does"), ("t2", "your"), ("t3", "go"), ("t4", "sister"),
         ("t5", "to"), ("t6", "school"), ("t7", "by"), ("t8", "bike"),
         ("t9", "goes")],
        ["t1", "t2", "t4", "t3", "t5", "t6", "t7", "t8"],
        "你妹妹骑自行车上学吗？",
        "Does 已带 -s，后面用原形 go；goes 是干扰项。", 3, "question_inversion"))

    # ---- apply：否定/疑问变形 + 填空（6）----
    out.append(transform(
        "IT-SVA-17", "按要求改写句子，保持句意不变。",
        "My sister watches TV after dinner.", "改为否定句",
        ["My sister doesn't watch TV after dinner.",
         "My sister does not watch TV after dinner."],
        "watches 是第三人称单数，否定要还原：doesn't watch。", 3, "negation_aux"))
    out.append(transform(
        "IT-SVA-18", "按要求改写句子，保持句意不变。",
        "The boys play basketball on Sundays.", "改为一般疑问句",
        ["Do the boys play basketball on Sundays?",
         "Do the boys play basketball on Sunday?"],
        "主语 the boys 是复数，借助 do，位置提到句首。", 3, "plural_subject"))
    out.append(transform(
        "IT-SVA-19", "按要求改写句子，保持句意不变。",
        "Tom goes to school by bus.", "改为一般疑问句",
        ["Does Tom go to school by bus?"],
        "Tom 单数 → Does 提前，goes 回原形 go。", 4, "question_inversion"))
    out.append(transform(
        "IT-SVA-20", "按要求改写句子，保持句意不变。",
        "My parents work in a hospital.", "改为否定句",
        ["My parents don't work in a hospital.",
         "My parents do not work in a hospital."],
        "主语复数 → don't + 原形，不要用 doesn't。", 3, "plural_subject"))
    out.append(fill(
        "IT-SVA-21", "用括号里的词的正确形式填空。", "The little boy {{b1}} to be a doctor.",
        "b1", "wants", None, "want",
        "the little boy 是单数，want 变 wants。", 2, "3sg"))
    out.append(fill(
        "IT-SVA-22", "选出正确的助动词填空。", "{{b1}} your friends like music?",
        "b1", "Do", ["do"], "Do / Does",
        "your friends 是复数，助动词用 Do。", 3, "question_inversion"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-SVA-23", "选正确的形式填空。", "Neither Tom nor his friends ___ interested in the film.",
        [("a", "are"), ("b", "is"), ("c", "was"), ("d", "be")], ["a"],
        "neither…nor 用就近原则，靠近动词的是 friends（复数）→ are。", 5, "proximity"))
    out.append(choice(
        "IT-SVA-24", "选正确的形式填空。", "The number of students in our school ___ about 1,200.",
        [("a", "is"), ("b", "are"), ("c", "were"), ("d", "be")], ["a"],
        "the number of + 复数名词，中心词是 number（单数）→ is；a number of 才用复数。", 5, "number_of"))
    out.append(choice(
        "IT-SVA-25", "选正确的形式填空。", "Each of the boys ___ a school bag.",
        [("a", "has"), ("b", "have"), ("c", "having"), ("d", "had")], ["a"],
        "each of 视为单数 → has。", 4, "each_of"))
    out.append(error_fix(
        "IT-SVA-26", "句中有一处主谓一致错误，改正它。", "The news are very good today.",
        "are", "is",
        "news 形式是复数，但作不可数名词，谓语用单数 is。", 4, "news_uncountable"))
    out.append(translate(
        "IT-SVA-27", "翻译成英文，注意主谓一致。", "我妈妈每天六点起床。",
        ["My mother gets up at six every day.",
         "My mother gets up at six every morning."],
        ["gets"],
        "主语 my mother 单数 → gets；every day 表示一般现在时。", 4, "3sg"))
    out.append(translate(
        "IT-SVA-28", "翻译成英文，注意并列主语。", "汤姆和他的哥哥都擅长数学。",
        ["Tom and his brother are good at math.",
         "Tom and his brother are good at maths."],
        ["are", "good"],
        "and 并列主语 → 复数，be 用 are，不能用 is。", 5, "compound_subject"))

    return out


def levels(item_ids: list[str]) -> list[dict]:
    groups = {
        "L-SVA-1": ("teach", 1, "规则讲解：谓语跟着主语变", []),
        "L-SVA-2": ("drill", 2, "认一致：人称、名词与并列主语", item_ids[0:8]),
        "L-SVA-3": ("drill", 3, "改错与拼句", item_ids[8:16]),
        "L-SVA-4": ("apply", 4, "否定与疑问变形", item_ids[16:22]),
        "L-SVA-5": ("boss", 5, "综合闯关", item_ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, ids) in groups.items():
        lv = {
            "id": lid, "point_id": POINT_ID, "order": order,
            "kind": kind, "title": title, "item_ids": ids,
        }
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-SVA-2", "L-SVA-3", "L-SVA-4"], "min_stars": 1,
            }
        out.append(lv)
    return out


def point(level_ids: list[str]) -> dict:
    return {
        "id": POINT_ID,
        "code": "SVA-3SG",
        "title": "主语动词一致性（主谓一致）",
        "stage": "junior",
        "cefr": "A2",
        "grade": "七年级上",
        "category": "syntax",
        "summary": "谓语单复数跟随主语中心词，覆盖名词主语、并列主语与疑问倒装。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": level_ids,
        "legacy_id": "grammar-subject-verb-agreement",
        "source_ref": "chapter-11",
        "is_exam_key": True,
        "status": "live",
    }


def build() -> dict:
    its = items()
    assert len(its) == 28, len(its)
    assert len({i["id"] for i in its}) == 28
    lvs = levels([i["id"] for i in its])
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-AGREEMENT-LIVE",
            "title": "主谓一致（1 点 / 4 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-subject-verb-agreement（chapter-11）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{
            "id": "U-AGREEMENT", "title": "Unit 4 主谓一致", "order": 4,
            "point_ids": [POINT_ID],
        }],
        "points": [point([lv["id"] for lv in lvs])],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.agreement.live.json")))
    ap.add_argument("--stdout", action="store_true")
    args = ap.parse_args()

    pack = build()
    if args.stdout:
        from collections import Counter
        print("points", len(pack["points"]), "levels", len(pack["levels"]), "items", len(pack["items"]))
        print(Counter(i["type"] for i in pack["items"]))
        print(Counter(lv["kind"] for lv in pack["levels"]))
        return
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
