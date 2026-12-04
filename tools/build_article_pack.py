"""生成「名词词组与冠词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

冠词题最容易出的两类错：题干里的 a/an 与真实音素不一致（an hour / a university），
以及 error_span 指向单个字母导致前端高亮错位。所以这里所有 a/an 判断题都按**音素**设计，
错句区间统一由 `find()` 反算并断言唯一命中。

运行：

    python3 build_article_pack.py --out ../pack.article.live.json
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

POINT_ID = "G-NOUN-PHRASE-ARTICLE"
EK = "error_kind:article"

TEACH_CARDS = [
    {
        "title": "a 还是 an：看读音，不看字母",
        "body_md": "a / an 的选择只看**后面单词的第一个音素**，不看首字母。\n\n"
        "辅音音素开头 → a：a book、a university（/juː/ 是辅音）、a useful tool、a European city。\n\n"
        "元音音素开头 → an：an apple、an hour（h 不发音）、an honest boy、an English teacher、an MBA。\n\n"
        "所以 `a university` 和 `an hour` 看起来违反字母规则，其实都符合读音规则。",
        "examples": [
            {"en": "He is an honest boy.", "zh": "他是个诚实的男孩。"},
            {"en": "It is a useful book.", "zh": "这是一本有用的书。"},
            {"en": "She waited for an hour.", "zh": "她等了一个小时。"},
        ],
        "pitfall": "按首字母填 a/an 是最高频错因；先在心里读一遍这个词。",
    },
    {
        "title": "the 的三个高频理由",
        "body_md": "定冠词表示「说话双方都确定是哪一个」。K12 阶段主要记四类：\n\n"
        "1. **再次提到**：I saw a cat. The cat was black.\n"
        "2. **独一无二**：the sun、the moon、the Great Wall。\n"
        "3. **最高级 / 序数词**：the tallest boy、the first day。\n"
        "4. **固定搭配**：play the piano（乐器）、the Browns（一家人）、the number of（……的数量）。\n\n"
        "江河、海洋、山脉、群岛也常带 the：the Yellow River、the Pacific。",
        "examples": [
            {"en": "The sun rises in the east.", "zh": "太阳从东方升起。"},
            {"en": "He plays the piano very well.", "zh": "他钢琴弹得很好。"},
            {"en": "The Browns are having dinner now.", "zh": "布朗一家正在吃晚饭。"},
        ],
        "pitfall": "乐器要 the，球类不要 the：play the violin / play football。这两个搭配经常被混在一起考。",
    },
    {
        "title": "什么时候什么都不填（零冠词）",
        "body_md": "零冠词不是「漏了」，是本来就不该加。高频六类：\n\n"
        "- 三餐：have breakfast / lunch / dinner\n"
        "- 球类、棋类：play football / basketball / chess\n"
        "- 学科、语言：study math / speak English\n"
        "- 交通方式：by bus / by bike / on foot\n"
        "- 复数名词泛指：Books are useful.\n"
        "- 不可数名词泛指：Water is important.\n\n"
        "对比：`go to school` 是去上学（目的），`go to the school` 是去那所学校（地点）。",
        "examples": [
            {"en": "We have breakfast at seven.", "zh": "我们七点吃早饭。"},
            {"en": "They play football after school.", "zh": "他们放学后踢足球。"},
            {"en": "He goes to school by bike every day.", "zh": "他每天骑自行车上学。"},
        ],
        "pitfall": "go to school / go to the school 只差一个 the，含义完全不同，阅读题常拿它做干扰。",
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
        "explanation": explanation, "tags": [EK, tag],
    }


def fill(iid: str, stem: str, template: str, answer: str, cue: str,
         explanation: str, difficulty: int, tag: str,
         accept: list[str] | None = None) -> dict:
    blank = {"id": "b1", "answer": answer}
    if accept:
        blank["accept"] = accept
    if cue:
        blank["cue"] = cue
    return {
        "id": iid, "point_id": POINT_ID, "type": "fill_blank", "difficulty": difficulty,
        "stem": stem,
        "payload": {"template": template, "blanks": [blank]},
        "explanation": explanation, "tags": [EK, tag],
    }


def error_fix(iid: str, stem: str, sentence: str, wrong: str, correct: str,
              explanation: str, difficulty: int, tag: str) -> dict:
    pattern = r"(?<![A-Za-z])" + re.escape(wrong) + r"(?![A-Za-z])"
    found = list(re.finditer(pattern, sentence))
    assert len(found) == 1, f"{iid}: 片段命中 {len(found)} 次：{wrong}"
    start = found[0].start()
    return {
        "id": iid, "point_id": POINT_ID, "type": "error_fix", "difficulty": difficulty,
        "stem": stem,
        "payload": {
            "sentence": sentence,
            "error_span": [start, start + len(wrong)],
            "correct": correct,
        },
        "explanation": explanation, "tags": [EK, tag],
    }


def build_sentence(iid: str, stem: str, pairs: list[tuple[str, str]],
                   answer_ids: list[str], zh: str, explanation: str,
                   difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "sentence_build", "difficulty": difficulty,
        "stem": stem,
        "payload": {
            "tokens": [{"id": t, "text": x} for t, x in pairs],
            "answers": [answer_ids], "zh": zh,
        },
        "explanation": explanation, "tags": [EK, tag],
    }


def transform(iid: str, stem: str, source: str, instruction: str,
              answers: list[str], explanation: str, difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "transform", "difficulty": difficulty,
        "stem": stem,
        "payload": {"source": source, "instruction": instruction, "answers": answers},
        "explanation": explanation, "tags": [EK, tag],
    }


def translate(iid: str, stem: str, zh: str, answers: list[str],
              required: list[str], forbid: list[str], explanation: str,
              difficulty: int, tag: str) -> dict:
    return {
        "id": iid, "point_id": POINT_ID, "type": "translate", "difficulty": difficulty,
        "stem": stem,
        "payload": {"zh": zh, "answers": answers,
                    "required_tokens": required, "forbid_tokens": forbid},
        "explanation": explanation, "tags": [EK, tag],
    }


def items() -> list[dict]:
    out: list[dict] = []

    # ---- drill 1：a/an/the/零冠词 辨认（8）----
    out.append(choice(
        "IT-ART-01", "选出正确的冠词填空。", "I have ___ apple every morning.",
        [("a", "a"), ("b", "an"), ("c", "the"), ("d", "不填")], ["b"],
        "apple 以元音音素 /æ/ 开头，用 an。", 1, "indefinite_vowel_sound"))
    out.append(choice(
        "IT-ART-02", "选出正确的冠词填空。", "She is ___ honest girl.",
        [("a", "a"), ("b", "an"), ("c", "the"), ("d", "不填")], ["b"],
        "honest 的 h 不发音，首音素是 /ɒ/，用 an。", 3, "silent_h"))
    out.append(choice(
        "IT-ART-03", "选出正确的冠词填空。", "He plays ___ piano very well.",
        [("a", "a"), ("b", "an"), ("c", "the"), ("d", "不填")], ["c"],
        "乐器前用定冠词：play the piano。", 2, "the_instrument"))
    out.append(choice(
        "IT-ART-04", "选出正确的冠词填空。", "We play ___ football after school.",
        [("a", "a"), ("b", "an"), ("c", "the"), ("d", "不填")], ["d"],
        "球类运动前不加冠词：play football。", 2, "zero_sport"))
    out.append(choice(
        "IT-ART-05", "选出正确的冠词填空。", "___ sun rises in the east.",
        [("a", "A"), ("b", "An"), ("c", "The"), ("d", "不填")], ["c"],
        "太阳是独一无二的事物，用 The。", 1, "definite_unique"))

    out.append(fill(
        "IT-ART-06", "用 a / an 填空。", "My father is {{b1}} doctor.", "a", "a / an",
        "doctor 以辅音音素 /d/ 开头，用 a。", 1, "indefinite_consonant"))
    out.append(fill(
        "IT-ART-07", "用 a / an 填空。", "It took me {{b1}} hour to finish the work.", "an", "a / an",
        "hour 的 h 不发音，首音素是 /aʊ/，用 an。", 3, "silent_h"))
    out.append(fill(
        "IT-ART-08", "用 a / an 填空。", "There is {{b1}} university near my home.", "a", "a / an",
        "university 读 /juːnɪˈvɜːsəti/，首音素是辅音 /j/，用 a。", 4, "yu_sound"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-ART-09", "句中有一处冠词错误，改正它。", "I want to be a engineer.",
        "a", "an",
        "engineer 以元音音素开头，用 an。", 1, "indefinite_vowel_sound"))
    out.append(error_fix(
        "IT-ART-10", "句中有一处冠词错误，改正它。", "He goes to the school by bike every day.",
        "the school", "school",
        "go to school 是去上学，表示目的，不加 the；加了 the 指“那所学校”。", 4, "zero_institution"))
    out.append(error_fix(
        "IT-ART-11", "句中有一处冠词错误，改正它。", "She plays the football with her brother.",
        "the football", "football",
        "球类运动前不加冠词：play football。", 2, "zero_sport"))
    out.append(error_fix(
        "IT-ART-12", "句中有一处冠词错误，改正它。", "I bought a umbrella yesterday.",
        "a", "an",
        "umbrella 以元音音素 /ʌ/ 开头，用 an。", 1, "indefinite_vowel_sound"))
    out.append(error_fix(
        "IT-ART-13", "句中有一处冠词错误，改正它。", "The girl in red is a honest student.",
        "a", "an",
        "honest 的 h 不发音，用 an。", 3, "silent_h"))

    out.append(build_sentence(
        "IT-ART-14", "把词块排成一句通顺的英文。",
        [("t1", "have"), ("t2", "an"), ("t3", "I"), ("t4", "every"),
         ("t5", "apple"), ("t6", "day"), ("t7", "a")],
        ["t3", "t1", "t2", "t5", "t4", "t6"],
        "我每天吃一个苹果。",
        "apple 元音音素开头用 an；a 是干扰项。", 1, "indefinite_vowel_sound"))
    out.append(build_sentence(
        "IT-ART-15", "把词块排成一句通顺的英文。",
        [("t1", "plays"), ("t2", "the"), ("t3", "He"), ("t4", "after"),
         ("t5", "piano"), ("t6", "school"), ("t7", "a")],
        ["t3", "t1", "t2", "t5", "t4", "t6"],
        "他放学后弹钢琴。",
        "乐器前用 the；a 是干扰项。", 2, "the_instrument"))
    out.append(build_sentence(
        "IT-ART-16", "把词块排成一句通顺的英文。",
        [("t1", "is"), ("t2", "a"), ("t3", "My"), ("t4", "nurse"),
         ("t5", "mother"), ("t6", "an")],
        ["t3", "t5", "t1", "t2", "t4"],
        "我妈妈是一名护士。",
        "nurse 辅音音素开头用 a；an 是干扰项。", 1, "indefinite_consonant"))

    # ---- apply：定冠词与零冠词（6）----
    out.append(fill(
        "IT-ART-17", "用 the 或 a/an 填空。",
        "{{b1}} Great Wall is famous all over the world.", "The", "the / -",
        "长城是独一无二的地标，用 The。", 2, "definite_unique"))
    out.append(fill(
        "IT-ART-18", "用 a / an 填空。", "This is {{b1}} useful book for beginners.", "a", "a / an",
        "useful 读 /ˈjuːsfəl/，首音素是辅音 /j/，用 a。", 4, "yu_sound"))
    out.append(fill(
        "IT-ART-19", "用 the 或 a/an 填空。",
        "{{b1}} Browns are having dinner now.", "The", "the / -",
        "the + 姓氏复数表示“一家人”，用 The。", 4, "the_family"))
    out.append(fill(
        "IT-ART-20", "用 the 或 a/an 填空。",
        "Today is {{b1}} hottest day of the year.", "the", "the / -",
        "最高级前用定冠词 the。", 2, "the_superlative"))

    out.append(transform(
        "IT-ART-21", "把句子改为复数形式。", "This is an orange.", "改为复数句",
        ["These are oranges."],
        "this → these，is → are，an orange 的冠词在复数泛指时去掉：oranges。", 3, "plural_zero"))
    out.append(transform(
        "IT-ART-22", "把句子改为复数形式。", "The child is playing with a toy.", "改为复数句",
        ["The children are playing with toys."],
        "child → children，is → are；a toy 变复数后不再需要 a。", 4, "plural_zero"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-ART-23", "选出正确的冠词填空。", "There is ___ “h” in the word “hour”.",
        [("a", "a"), ("b", "an"), ("c", "the"), ("d", "不填")], ["b"],
        "字母 h 读 /eɪtʃ/，元音音素开头，用 an。", 5, "letter_name"))
    out.append(choice(
        "IT-ART-24", "选出正确的冠词填空。", "___ number of the students in our class is 45.",
        [("a", "A"), ("b", "An"), ("c", "The"), ("d", "不填")], ["c"],
        "the number of 表示“……的数量”，谓语用单数；a number of 才是“许多”。", 5, "the_number_of"))
    out.append(choice(
        "IT-ART-25", "选出正确的冠词组合填空。",
        "She can play ___ violin, but she can't play ___ basketball.",
        [("a", "the; the"), ("b", "the; 不填"), ("c", "不填; the"), ("d", "a; a")], ["b"],
        "乐器前用 the，球类前不加冠词：the violin / basketball。", 5, "instrument_vs_sport"))
    out.append(error_fix(
        "IT-ART-26", "句中有一处冠词错误，改正它。",
        "My uncle is a honest man.",
        "a", "an",
        "honest 的 h 不发音，首音素是 /ɒ/，用 an。", 4, "silent_h"))
    out.append(translate(
        "IT-ART-27", "翻译成英文，注意冠词。", "我每天早上去上学。",
        ["I go to school every morning.", "I go to school every day."],
        ["go", "school"], ["the school"],
        "go to school 表示去上学，school 前不加冠词。", 3, "zero_institution"))
    out.append(translate(
        "IT-ART-28", "翻译成英文，注意冠词。", "她是一名英语老师。",
        ["She is an English teacher."],
        ["an", "English"], [],
        "English 以元音音素 /ɪ/ 开头，用 an。", 2, "indefinite_vowel_sound"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-ART-1": ("teach", 1, "规则讲解：a/an、the、零冠词", []),
        "L-ART-2": ("drill", 2, "认冠词：音素、乐器、球类、独一无二", ids[0:8]),
        "L-ART-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-ART-4": ("apply", 4, "定冠词与复数泛指", ids[16:22]),
        "L-ART-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-ART-2", "L-ART-3", "L-ART-4"], "min_stars": 1,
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
        "code": "ART-A-AN-THE",
        "title": "名词词组与冠词",
        "stage": "junior",
        "cefr": "A2",
        "grade": "七年级上",
        "category": "morphology",
        "summary": "a/an 按音素选，the 表特指，零冠词覆盖三餐球类与固定搭配。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-noun-phrase-article",
        "source_ref": "chapter-02",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-ARTICLE-LIVE",
            "title": "名词词组与冠词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-noun-phrase-article（chapter-02）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-ARTICLE", "title": "Unit 5 冠词", "order": 5,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.article.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
