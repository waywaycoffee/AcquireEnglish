"""生成「形容词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

覆盖初高中会考的：
1. 形容词的两个位置（名词短语里 / 补语位置）与只能作补语的形容词；
2. 名词短语中形容词的顺序（限定词—数量—评价—大小—形状—新旧—颜色—国籍—材料）；
3. 比较级与最高级（-er/more、than、as…as、the + 最高级、比较级修饰语、the more…the more）。

    python3 build_adjective_pack.py --out ../pack.adjective.json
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

POINT_ID = "G-ADJECTIVE"
EK = "error_kind:adjective"

TEACH_CARDS = [
    {
        "title": "形容词的两个位置：名词短语里，或 be / 感官动词后面",
        "body_md": "形容词主要出现在两个位置：\n\n"
        "1. **名词短语里**（定语）：a **kind** teacher、two **red** apples；\n"
        "2. **补语位置**（表语）：She is **kind**. / The soup tastes **delicious**.\n\n"
        "有一部分形容词**只能作补语**，不能直接放在名词前：\n\n"
        "- afraid、asleep、awake、alive、alone、ashamed、ill、well（身体健康）\n\n"
        "所以要说 **a sleeping baby**，不能说 ~~an asleep baby~~；说 **a sick man**，不说 ~~an ill man~~（ill 作定语只表示“坏的”，如 ill news）。\n\n"
        "还有一批形容词后面固定跟某个介词：afraid **of**、good **at**、interested **in**、"
        "worried **about**、full **of**、similar **to**。",
        "examples": [
            {"en": "She is afraid of the dark.", "zh": "她怕黑。"},
            {"en": "The baby is asleep.", "zh": "宝宝睡着了。"},
            {"en": "He is good at maths.", "zh": "他擅长数学。"},
        ],
        "pitfall": "afraid / asleep / alone 这类词不能放名词前；“一个睡着的婴儿”是 a sleeping baby。",
    },
    {
        "title": "形容词扎堆时的顺序",
        "body_md": "一个名词前堆了几个形容词，顺序大致是：\n\n"
        "**限定词 → 数量 → 评价 → 大小 → 形状 → 新旧 → 颜色 → 国籍 → 材料 → 名词**\n\n"
        "- a **lovely little round old brown Chinese wooden** table\n"
        "- two **big new** houses\n\n"
        "平时很少堆到这么长，常见的是两三个词，记住“**大小在新旧前、颜色在国籍前、材料紧贴名词**”就够应付考试。\n\n"
        "另外，修饰 **something / anything / nothing / everything** 时，形容词要**后置**："
        "something **important**、nothing **new**。",
        "examples": [
            {"en": "a small round wooden table", "zh": "一张小圆木桌"},
            {"en": "two big new houses", "zh": "两栋新大房子"},
            {"en": "I have something important to say.", "zh": "我有重要的事要说。"},
        ],
        "pitfall": "不能说 a wooden small round table；材料类形容词永远贴着名词。",
    },
    {
        "title": "比较级与最高级：谁跟谁比、比到什么程度",
        "body_md": "**1. 形式**\n"
        "- 单音节、部分双音节加 -er / -est：tall → taller → tallest；easy → easier → easiest\n"
        "- 多音节用 more / most：interesting → more interesting → most interesting\n"
        "- 不规则：good/well → better → best；bad → worse → worst；many/much → more → most；little → less → least\n\n"
        "**2. 句式**\n"
        "- A is **taller than** B.\n"
        "- A is **as tall as** B.（原级）\n"
        "- A is **the tallest** of the three. / A is the tallest **in** his class.\n\n"
        "**3. 修饰与递进**\n"
        "- 比较级前可以加 much / far / a lot / even / a little 表示程度，**不能用 very**：much taller ✔ / ~~very taller~~ ✘\n"
        "- the + 比较级, the + 比较级：**The more** you read, **the more** you know.",
        "examples": [
            {"en": "He is much taller than his brother.", "zh": "他比他弟弟高得多。"},
            {"en": "This is the most interesting book I have ever read.", "zh": "这是我读过的最有趣的书。"},
            {"en": "The more you practise, the better you become.", "zh": "练得越多，进步越大。"},
        ],
        "pitfall": "比较级不能加 very，也不能既加 -er 又加 more（~~more taller~~）。than 后面接代词时，口语可用 me，书面考试用 I。",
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

    # ---- drill 1：位置、顺序、比较级基础（8）----
    out.append(choice(
        "IT-AJ-01", "选出正确的形式填空。", "She is afraid ___ the dark.",
        [("a", "of"), ("b", "from"), ("c", "at"), ("d", "about")], ["a"],
        "afraid 后面固定用 of。", 1, "adj_prep"))
    out.append(choice(
        "IT-AJ-02", "下面哪个形容词不能放在名词前？",
        "选出只能作补语的形容词：___",
        [("a", "asleep"), ("b", "happy"), ("c", "careful"), ("d", "quiet")], ["a"],
        "asleep / awake / alive / afraid 这类词只能作补语。", 2, "predicative_only"))
    out.append(choice(
        "IT-AJ-03", "选出顺序正确的表达。", "一张小圆木桌：a ___ table",
        [("a", "small round wooden"), ("b", "round small wooden"),
         ("c", "wooden small round"), ("d", "small wooden round")], ["a"],
        "顺序是大小—形状—材料，材料贴着名词。", 3, "order"))
    out.append(choice(
        "IT-AJ-04", "选出正确的形式填空。", "She is ___ than her sister.",
        [("a", "tall"), ("b", "taller"), ("c", "more tall"), ("d", "tallest")], ["b"],
        "单音节形容词加 -er，不用 more。", 1, "comparative"))
    out.append(fill(
        "IT-AJ-05", "填入正确的比较级形式。",
        "This book is {{b1}} interesting than that one.", "more", "interesting 是多音节",
        "多音节形容词用 more + 原级。", 2, "comparative"))
    out.append(choice(
        "IT-AJ-06", "选出正确的形式填空。", "This is ___ film I have ever seen.",
        [("a", "best"), ("b", "the best"), ("c", "the better"), ("d", "better")], ["b"],
        "最高级前要加 the。", 2, "superlative"))
    out.append(fill(
        "IT-AJ-07", "填入一个词，表示“得多”。",
        "He is {{b1}} older than me.", "much", "修饰比较级",
        "比较级前用 much / far / a lot 表示程度，不能用 very。", 2, "degree"))
    out.append(choice(
        "IT-AJ-08", "选出正确的形式填空。",
        "The ___ you read, the ___ you know.",
        [("a", "more; more"), ("b", "much; much"), ("c", "most; most"), ("d", "many; many")], ["a"],
        "the + 比较级, the + 比较级，表示“越……越……”。", 3, "the_more"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-AJ-09", "句中有一处比较级错误，改正它。",
        "She is more taller than me.", "more taller", "taller",
        "taller 已经是比较级，不能再加 more。", 2, "comparative"))
    out.append(error_fix(
        "IT-AJ-10", "句中有一处形容词位置错误，改正它。",
        "The asleep baby is crying.", "asleep", "sleeping",
        "asleep 只能作补语，作定语要用 sleeping。", 3, "predicative_only"))
    out.append(error_fix(
        "IT-AJ-11", "句中有一处介词错误，改正它。",
        "He is afraid from dogs.", "from", "of",
        "afraid of 是固定搭配。", 2, "adj_prep"))
    out.append(error_fix(
        "IT-AJ-12", "句中有一处最高级错误，改正它。",
        "This is the most easy question.", "most easy", "easiest",
        "easy 是双音节词，最高级用 easiest，不加 most。", 3, "superlative"))
    out.append(error_fix(
        "IT-AJ-13", "句中有一处程度修饰错误，改正它。",
        "My sister is very taller than me.", "very", "much",
        "比较级不能用 very 修饰，要用 much。", 3, "degree"))

    out.append(build_sentence(
        "IT-AJ-14", "把词块排成一句通顺的英文。",
        [("t1", "big"), ("t2", "a"), ("t3", "house"), ("t4", "old"),
         ("t5", "red"), ("t6", "brick"), ("t7", "new")],
        ["t2", "t1", "t4", "t5", "t6", "t3"],
        "一座又大又旧的红砖房子",
        "顺序：大小—新旧—颜色—材料—名词。", 4, "order"))
    out.append(build_sentence(
        "IT-AJ-15", "把词块排成一句通顺的英文。",
        [("t1", "Tom"), ("t2", "is"), ("t3", "taller"), ("t4", "than"),
         ("t5", "his"), ("t6", "brother"), ("t7", "tallest")],
        ["t1", "t2", "t3", "t4", "t5", "t6"],
        "汤姆比他弟弟高。",
        "比较级 taller + than；tallest 是干扰项。", 2, "comparative"))
    out.append(build_sentence(
        "IT-AJ-16", "把词块排成一句通顺的英文。",
        [("t1", "This"), ("t2", "book"), ("t3", "is"), ("t4", "as"),
         ("t5", "interesting"), ("t6", "as"), ("t7", "that"), ("t8", "one"),
         ("t9", "more")],
        ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
        "这本书和那本一样有趣。",
        "as + 原级 + as，两边都用原级；中间不能出现 more。", 3, "as_as"))

    # ---- apply：改写、后置、句子级（6）----
    out.append(transform(
        "IT-AJ-17", "用最高级改写句子。",
        "No other city in China is bigger than Shanghai.", "改成 the + 最高级",
        ["Shanghai is the biggest city in China."],
        "比较级 + than any other = 最高级；注意 biggest 双写 g。", 4, "superlative"))
    out.append(transform(
        "IT-AJ-18", "用比较级改写句子。",
        "He is the tallest in his class.", "改成 taller than any other",
        ["He is taller than any other student in his class."],
        "最高级可换成“比较级 + than any other + 单数名词”。", 4, "comparative"))
    out.append(fill(
        "IT-AJ-19", "填入正确的形式。",
        "The more you practise, the {{b1}} you will become.", "better", "good 的比较级",
        "the + 比较级, the + 比较级；good 的比较级是 better。", 3, "the_more"))
    out.append(choice(
        "IT-AJ-20", "选出正确的表达。", "I have ___ to tell you.",
        [("a", "important something"), ("b", "something important"),
         ("c", "some important thing"), ("d", "important anything")], ["b"],
        "修饰 something / anything / nothing 的形容词要后置。", 3, "postpositive"))
    out.append(choice(
        "IT-AJ-21", "选出正确的形式填空。", "There is nothing ___ with the machine.",
        [("a", "wrong"), ("b", "wrongly"), ("c", "wrongly wrong"), ("d", "more wrong")], ["a"],
        "nothing wrong：形容词后置，wrong 本身就是形容词。", 3, "postpositive"))
    out.append(translate(
        "IT-AJ-22", "翻译成英文。", "这本书比那本有趣得多。",
        ["This book is much more interesting than that one."],
        ["much more interesting", "than"], ["very more"],
        "多音节用 more interesting，程度用 much 修饰。", 4, "degree"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-AJ-23", "选出正确的形式填空。", "She is ___ of the two sisters.",
        [("a", "taller"), ("b", "the taller"), ("c", "more tall"), ("d", "the tallest")], ["b"],
        "两者相比用比较级，且要加 the 特指那一个。", 5, "comparative"))
    out.append(error_fix(
        "IT-AJ-24", "句中有一处比较范围错误，改正它。",
        "Beijing is bigger than any city in China.", "any city", "any other city",
        "同范围内比较要加 other，否则把自己也比进去了。", 5, "comparative"))
    out.append(translate(
        "IT-AJ-25", "翻译成英文。", "他比我高得多。",
        ["He is much taller than I am.", "He is much taller than me."],
        ["much taller", "than"], ["very taller"],
        "much 修饰比较级；口语 than me 也可。", 4, "degree"))
    out.append(fill(
        "IT-AJ-26", "填入一个词。",
        "This is {{b1}} most interesting book I have ever read.", "the", "最高级前的冠词",
        "最高级前加 the。", 4, "superlative"))
    out.append(choice(
        "IT-AJ-27", "选出正确的形式填空。", "It was ___ film that we all cried.",
        [("a", "so moving"), ("b", "such a moving"), ("c", "so a moving"), ("d", "such moving")], ["b"],
        "such + a/an + 形容词 + 名词 + that；so 后面直接跟形容词。", 5, "so_such"))
    out.append(error_fix(
        "IT-AJ-28", "句中有一处所有格遗漏，改正它。",
        "My hair is longer than my sister.", "my sister", "my sister's",
        "比较对象要一致：我的头发和妹妹的头发比，不能和妹妹本人比。", 5, "comparative"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-AJ-1": ("teach", 1, "规则讲解：两个位置、堆叠顺序、比较级与最高级", []),
        "L-AJ-2": ("drill", 2, "位置、顺序与比较级基础", ids[0:8]),
        "L-AJ-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-AJ-4": ("apply", 4, "最高级与比较级互改、后置形容词", ids[16:22]),
        "L-AJ-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-AJ-2", "L-AJ-3", "L-AJ-4"], "min_stars": 1,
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
        "code": "ADJECTIVE-POSITION-DEGREE",
        "title": "形容词",
        "stage": "junior",
        "cefr": "A2",
        "grade": "初二—高一",
        "category": "morphology",
        "summary": "形容词的两个位置与只能作补语的词、堆叠顺序、比较级与最高级。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-adjective",
        "source_ref": "chapter-07",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ADJECTIVE-LIVE",
            "title": "形容词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-adjective（chapter-07）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ADJECTIVE", "title": "Unit 12 形容词", "order": 12,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.adjective.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
