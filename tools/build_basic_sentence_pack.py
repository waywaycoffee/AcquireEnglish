"""生成「基本句型及补语」语法点的完整 pack（1 点 / 5 关 / 28 题）。

这个点是所有句法点的前置，题目只考三件事：
1. 认出五种基本句型（S+V / S+V+O / S+V+C / S+V+O+O / S+V+O+C）；
2. 分清补语修饰主语还是宾语；
3. 系动词后用形容词而不是副词，双宾语顺序 give sb sth。

错句的 error_span 统一用词边界正则定位并断言唯一命中。

    python3 build_basic_sentence_pack.py --out ../pack.basic_sentence.live.json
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

POINT_ID = "G-BASIC-SENTENCE-COMPLEMENT"
EK = "error_kind:basic_sentence_pattern"

TEACH_CARDS = [
    {
        "title": "五种基本句型，一句话一张图",
        "body_md": "所有英语句子都能归到五种骨架里：\n\n"
        "1. **S + V**：Birds fly.\n"
        "2. **S + V + O**：She reads books.\n"
        "3. **S + V + C**：He is a doctor.（C 说明主语）\n"
        "4. **S + V + O + O**：My mother gave me a book.\n"
        "5. **S + V + O + C**：We call him Tom.（C 说明宾语）\n\n"
        "判断顺序：先找谓语动词，再看动词后面有没有宾语，最后看剩下的成分是补充谁。",
        "examples": [
            {"en": "The baby cried.", "zh": "婴儿哭了。（S+V）"},
            {"en": "My sister bought a dress.", "zh": "我姐姐买了一条裙子。（S+V+O）"},
            {"en": "The soup tastes good.", "zh": "汤尝起来不错。（S+V+C）"},
        ],
        "pitfall": "第 4 和第 5 种都出现「动词 + 两个东西」，区别是第二个东西是不是在说明第一个：give me a book 是双宾语，call him Tom 是宾补。",
    },
    {
        "title": "补语：说明主语还是说明宾语",
        "body_md": "补语的作用是「把意思补完整」，它和主语/宾语之间有逻辑上的等同或状态关系。\n\n"
        "**主语补足语（表语）**：放在系动词后，说明主语是什么、怎么样。\n"
        "He is a teacher. / The leaves turn yellow.\n\n"
        "**宾语补足语**：放在宾语后，说明宾语是什么、怎么样。\n"
        "We call him Tom. / Please keep the room clean. / The story made us laugh.\n\n"
        "检验办法：把补语和它说明的成分单独连起来读——He is a teacher / Him is Tom（错，说明是宾补）。",
        "examples": [
            {"en": "We call him Tom.", "zh": "我们叫他汤姆。（him 是宾语，Tom 是宾补）"},
            {"en": "Please keep the classroom clean.", "zh": "请保持教室干净。（clean 说明 classroom）"},
        ],
        "pitfall": "把宾补当成第二个宾语，是双宾语和宾补混淆的根源。",
    },
    {
        "title": "系动词后面跟形容词，不跟副词",
        "body_md": "系动词不表示动作，而表示状态或变化，常见的有：\n\n"
        "be / become / get / turn / look / sound / taste / smell / feel / seem / stay / keep\n\n"
        "它们后面接**形容词**作表语：The flowers smell nice. / The music sounds beautiful.\n\n"
        "对比实义动词：She looked at me angrily.（looked 是动作，用副词修饰动作）\n"
        "而 She looked angry.（looked 是系动词，用形容词说明主语状态）",
        "examples": [
            {"en": "The music sounds beautiful.", "zh": "这首音乐听起来很美。"},
            {"en": "The leaves turn yellow in autumn.", "zh": "树叶在秋天变黄。"},
            {"en": "He became a doctor last year.", "zh": "他去年成了医生。"},
        ],
        "pitfall": "smells nicely / sounds beautifully 是最常见的系动词错误：这里是说明主语，必须用形容词。",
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

    # ---- drill 1：认句型与补语（8）----
    out.append(choice(
        "IT-BSC-01", "选出属于「主语 + 谓语」（S+V）的句子。",
        "下列哪一句只有主语和谓语？",
        [("a", "Birds fly."), ("b", "She reads books."),
         ("c", "He is happy."), ("d", "We call him Tom.")], ["a"],
        "Birds fly 只有主语和不及物动词；其余分别带宾语、表语、宾补。", 1, "pattern_sv"))
    out.append(choice(
        "IT-BSC-02", "选出属于「主语 + 谓语 + 宾语」（S+V+O）的句子。",
        "下列哪一句是 S+V+O？",
        [("a", "They arrived."), ("b", "My sister bought a dress."),
         ("c", "The cake smells nice."), ("d", "She gave me a pen.")], ["b"],
        "bought 的宾语是 a dress；d 是双宾语，c 是系表结构。", 2, "pattern_svo"))
    out.append(choice(
        "IT-BSC-03", "选出正确的成分名称。",
        "在 He is a teacher. 中，a teacher 是什么成分？",
        [("a", "宾语"), ("b", "表语（主语补足语）"),
         ("c", "宾语补足语"), ("d", "状语")], ["b"],
        "is 是系动词，后面的名词说明主语 he，作表语。", 2, "subject_complement"))
    out.append(choice(
        "IT-BSC-04", "选出正确的词填空。", "The soup tastes ___.",
        [("a", "good"), ("b", "well"), ("c", "goods"), ("d", "goodly")], ["a"],
        "taste 是系动词，后面用形容词 good 说明主语 the soup。", 2, "linking_adjective"))
    out.append(choice(
        "IT-BSC-05", "选出正确的词填空。", "We call him ___.",
        [("a", "Tom"), ("b", "Tom is"), ("c", "Tom's"), ("d", "to Tom")], ["a"],
        "call + 宾语 + 宾补，宾补用名词 Tom，不加系动词。", 3, "object_complement"))

    out.append(fill(
        "IT-BSC-06", "用括号里词的正确形式填空。",
        "My mother {{b1}} me a story every night.", "tells", "tell",
        "tell sb sth 是双宾语结构，主语单数用 tells。", 2, "double_object"))
    out.append(fill(
        "IT-BSC-07", "用括号里词的正确形式填空。",
        "The music sounds {{b1}}.", "beautiful", "beautiful",
        "sound 是系动词，后接形容词 beautiful 作表语。", 1, "linking_adjective"))
    out.append(fill(
        "IT-BSC-08", "用括号里词的正确形式填空。",
        "They made the room {{b1}}.", "clean", "clean",
        "make + 宾语 + 形容词作宾补，说明 the room 的状态。", 2, "object_complement"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-BSC-09", "句中有一处语序错误，改正它。", "She gave a book me.",
        "a book me", "me a book",
        "give sb sth 是双宾语，间接宾语（人）在前：gave me a book。", 3, "double_object"))
    out.append(error_fix(
        "IT-BSC-10", "句中有一处词形错误，改正它。", "The flowers smell nicely.",
        "nicely", "nice",
        "smell 是系动词，说明主语用形容词 nice，不用副词。", 2, "linking_adjective"))
    out.append(error_fix(
        "IT-BSC-11", "句中有一处词形错误，改正它。", "We made him happily.",
        "happily", "happy",
        "make + 宾语 + 宾补，说明 him 的状态用形容词 happy。", 3, "object_complement"))
    out.append(error_fix(
        "IT-BSC-12", "句中有一处结构错误，改正它。", "My father is works in a hospital.",
        "is works", "works",
        "一个句子只能有一个谓语；is 和 works 不能并列，去掉 is。", 3, "double_predicate"))
    out.append(error_fix(
        "IT-BSC-13", "句中有一处词形错误，改正它。", "He became happily when he heard the news.",
        "happily", "happy",
        "become 是系动词，后接形容词 happy 作表语。", 2, "linking_adjective"))

    out.append(build_sentence(
        "IT-BSC-14", "把词块排成一句通顺的英文。",
        [("t1", "gave"), ("t2", "me"), ("t3", "My"), ("t4", "a"),
         ("t5", "mother"), ("t6", "book"), ("t7", "to")],
        ["t3", "t5", "t1", "t2", "t4", "t6"],
        "我妈妈给了我一本书。",
        "双宾语顺序：give + 人 + 物；to 是干扰项。", 3, "double_object"))
    out.append(build_sentence(
        "IT-BSC-15", "把词块排成一句通顺的英文。",
        [("t1", "sounds"), ("t2", "The"), ("t3", "beautifully"),
         ("t4", "music"), ("t5", "beautiful")],
        ["t2", "t4", "t1", "t5"],
        "这首音乐听起来很美。",
        "sound 是系动词，用形容词 beautiful；beautifully 是干扰项。", 2, "linking_adjective"))
    out.append(build_sentence(
        "IT-BSC-16", "把词块排成一句通顺的英文。",
        [("t1", "call"), ("t2", "him"), ("t3", "We"), ("t4", "Tom"),
         ("t5", "Tom is")],
        ["t3", "t1", "t2", "t4"],
        "我们叫他汤姆。",
        "call + 宾语 + 宾补，宾补不加 is；Tom is 是干扰项。", 3, "object_complement"))

    # ---- apply：补语与双宾语变形（6）----
    out.append(fill(
        "IT-BSC-17", "用括号里词的正确形式填空。",
        "The leaves turn {{b1}} in autumn.", "yellow", "yellow",
        "turn 表示“变成”，是系动词，后接形容词 yellow。", 1, "linking_adjective"))
    out.append(fill(
        "IT-BSC-18", "用括号里词的正确形式填空。",
        "Please keep the classroom {{b1}}.", "clean", "clean",
        "keep + 宾语 + 形容词作宾补。", 2, "object_complement"))
    out.append(fill(
        "IT-BSC-19", "用括号里词的正确形式填空。",
        "My aunt bought {{b1}} a new bike.", "me", "I",
        "buy sb sth 双宾语，人称代词用宾格 me。", 2, "double_object"))
    out.append(fill(
        "IT-BSC-20", "用括号里词的正确形式填空。",
        "The story made us {{b1}}.", "laugh", "laugh",
        "make sb do sth，宾补用动词原形 laugh。", 3, "object_complement"))

    out.append(transform(
        "IT-BSC-21", "改为否定句，保持句意相反。", "The soup tastes good.", "改为否定句",
        ["The soup doesn't taste good.", "The soup does not taste good."],
        "实义系动词 taste 的否定借助 doesn't，后面回原形 taste。", 3, "linking_adjective"))
    out.append(transform(
        "IT-BSC-22", "改为否定句，保持句意相反。", "She gave me a book.", "改为否定句",
        ["She didn't give me a book.", "She did not give me a book."],
        "gave 是过去式，否定用 didn't + 原形 give。", 3, "double_object"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-BSC-23", "选出属于「主语 + 谓语 + 宾语 + 宾语补足语」的句子。",
        "下列哪一句是 S+V+O+C？",
        [("a", "We call him Tom."), ("b", "She gave me a book."),
         ("c", "He is a doctor."), ("d", "They arrived.")], ["a"],
        "him 是宾语，Tom 补充说明 him，是宾补；b 是双宾语。", 4, "pattern_svoc"))
    out.append(choice(
        "IT-BSC-24", "选出正确的词填空。", "The cake smells ___, so I want to eat it.",
        [("a", "good"), ("b", "well"), ("c", "badly"), ("d", "goodly")], ["a"],
        "smell 是系动词，说明 cake 用形容词 good。", 3, "linking_adjective"))
    out.append(choice(
        "IT-BSC-25", "选出正确的动词填空。", "My uncle ___ us a funny story yesterday.",
        [("a", "told"), ("b", "said"), ("c", "spoke"), ("d", "talked")], ["a"],
        "tell sb sth 可接双宾语；say / speak / talk 不能直接跟“人 + 事”。", 4, "double_object"))
    out.append(error_fix(
        "IT-BSC-26", "句中有一处词形错误，改正它。", "The news made us happily.",
        "happily", "happy",
        "make + 宾语 + 宾补，说明 us 的状态用形容词 happy。", 4, "object_complement"))
    out.append(translate(
        "IT-BSC-27", "翻译成英文，注意双宾语结构。", "他给我们讲了一个有趣的故事。",
        ["He told us an interesting story."],
        ["told", "us"], ["said"],
        "tell sb sth 双宾语；said 不能带双宾语。", 4, "double_object"))
    out.append(translate(
        "IT-BSC-28", "翻译成英文，注意系动词。", "这首歌听起来很美。",
        ["This song sounds beautiful.", "The song sounds beautiful."],
        ["sounds", "beautiful"], [],
        "sound 是系动词，后接形容词 beautiful，不能用 beautifully。", 3, "linking_adjective"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-BSC-1": ("teach", 1, "规则讲解：五种句型与补语", []),
        "L-BSC-2": ("drill", 2, "认句型、认补语、认系动词", ids[0:8]),
        "L-BSC-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-BSC-4": ("apply", 4, "补语与双宾语", ids[16:22]),
        "L-BSC-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-BSC-2", "L-BSC-3", "L-BSC-4"], "min_stars": 1,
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
        "code": "BASIC-5-PATTERNS",
        "title": "基本句型及补语",
        "stage": "junior",
        "cefr": "A2",
        "grade": "七年级上",
        "category": "syntax",
        "summary": "五种基本句型，分清主补与宾补、双宾语与宾补。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-basic-sentence-complement",
        "source_ref": "chapter-01",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-BASIC-SENTENCE-LIVE",
            "title": "基本句型及补语（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-basic-sentence-complement（chapter-01）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-BASIC-SENTENCE", "title": "Unit 1 基本句型", "order": 1,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.basic_sentence.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
