"""生成「分词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

和 G-INFINITIVE / G-GERUND 的分工：
- 不定式只做 to do 的成分与固定搭配；
- 动名词只做 doing 当名词（主语/宾语/介词宾语）；
- 这一点只做 doing / done 的形容词性用法：定语、表语、宾补、状语，
  以及 -ing 与 -ed 的主动/被动、interesting/interested 这类选择。

    python3 build_participle_pack.py --out ../pack.participle.live.json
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

POINT_ID = "G-PARTICIPLE"
EK = "error_kind:participle"

TEACH_CARDS = [
    {
        "title": "分词就是动词变来的形容词",
        "body_md": "一个动词有两种分词：\n\n"
        "- **现在分词 doing**：主动、进行（a **sleeping** baby 正在睡的婴儿）\n"
        "- **过去分词 done**：被动、完成（a **broken** window 被打破的窗）\n\n"
        "分词能站的位置和形容词一样：\n\n"
        "- **定语**：the **falling** leaves / a **used** car\n"
        "- **表语**：The news is **exciting**. / I am **excited**.\n"
        "- **宾补**：I found the door **locked**.\n"
        "- **状语**：**Seeing** the teacher, the boys ran away.",
        "examples": [
            {"en": "Look at the sleeping baby.", "zh": "看那个睡着的婴儿。"},
            {"en": "I found the door locked.", "zh": "我发现门锁着。"},
            {"en": "Seeing the teacher, the boys ran away.", "zh": "看见老师，男孩们跑开了。"},
        ],
        "pitfall": "分词作定语放名词前（a broken cup），带宾语或状语时要放到名词后（the boy standing there）。",
    },
    {
        "title": "-ing 还是 -ed：看谁“发出”这个感觉",
        "body_md": "同一组词根，两个分词意思相反：\n\n"
        "| 形式 | 意思 | 常修饰 |\n|---|---|---|\n"
        "| interesting | 令人感兴趣的 | 物 / 事 |\n"
        "| interested | （人）感到有兴趣的 | 人 |\n"
        "| exciting / excited | 令人兴奋的 / 感到兴奋的 | 物 / 人 |\n"
        "| tiring / tired | 令人疲劳的 / 感到疲劳的 | 物 / 人 |\n\n"
        "一句话记法：**东西 -ing，人 -ed**；人也可以是 -ing，但那时是“这个人让别人有这种感觉”。\n"
        "The film is **boring**. I am **bored**. 不能说 I am boring（那是我很无聊、让人乏味）。",
        "examples": [
            {"en": "The film is boring.", "zh": "这部电影很无聊。"},
            {"en": "The students are bored.", "zh": "学生们觉得无聊。"},
            {"en": "He told us an exciting story.", "zh": "他给我们讲了一个令人兴奋的故事。"},
        ],
        "pitfall": "I am interesting 和 I am interested 意思完全不同，考试就考这一处。",
    },
    {
        "title": "从句简化：who is / because he was 都能省成分词",
        "body_md": "分词最常见的考点是“把从句压成分词短语”：\n\n"
        "- 定语从句：The man **who is standing** there → The man **standing** there\n"
        "- 原因状语：**Because he was tired**, he went to bed early → **Being tired**, he went to bed early\n"
        "- 被动一律用 done：The window **which was broken** → The window **broken**\n\n"
        "两个高频固定结构：\n\n"
        "- **have sth done**：I had my hair **cut**.（让某事被做）\n"
        "- **see/hear sb doing**：I saw him **crossing** the road.（看见正在做）\n"
        "  see/hear sb **do** 则是看见整个过程，别混。",
        "examples": [
            {"en": "The man standing there is my uncle.", "zh": "站在那里的那个人是我叔叔。"},
            {"en": "I had my hair cut yesterday.", "zh": "我昨天理了发。"},
            {"en": "I saw him crossing the road.", "zh": "我看见他正在过马路。"},
        ],
        "pitfall": "简化时主语要一致：Seeing from the hill, the city looks beautiful 是错的（看的人不是城市），要写 Seen from the hill。",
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

    # ---- drill 1：-ing / -ed 的基本选择（8）----
    out.append(choice(
        "IT-PTP-01", "选出正确的形式填空。", "The film was so ___ that I fell asleep.",
        [("a", "bored"), ("b", "boring"), ("c", "bore"), ("d", "bores")], ["b"],
        "修饰物（电影）用 -ing：boring 令人无聊的。", 1, "ing_vs_ed"))
    out.append(choice(
        "IT-PTP-02", "选出正确的形式填空。", "The children were ___ about the trip.",
        [("a", "exciting"), ("b", "excited"), ("c", "excite"), ("d", "excitement")], ["b"],
        "人感到兴奋用 -ed：be excited about sth。", 1, "ing_vs_ed"))
    out.append(fill(
        "IT-PTP-03", "用括号里词的正确形式填空。",
        "There is a {{b1}} window in the classroom.", "broken", "break",
        "窗户是被打破的，用过去分词 broken 作定语。", 2, "attributive"))
    out.append(fill(
        "IT-PTP-04", "用括号里词的正确形式填空。",
        "Don't wake the {{b1}} baby.", "sleeping", "sleep",
        "婴儿自己在睡，是主动进行，用现在分词 sleeping。", 2, "attributive"))
    out.append(choice(
        "IT-PTP-05", "选出正确的形式填空。", "The ___ girl ran away when she saw the dog.",
        [("a", "frightening"), ("b", "frightened"), ("c", "frighten"), ("d", "fright")], ["b"],
        "女孩自己害怕，用 -ed：frightened。", 2, "ing_vs_ed"))
    out.append(fill(
        "IT-PTP-06", "用括号里词的正确形式填空。",
        "The {{b1}} students went to bed early.", "tired", "tire",
        "学生自己感到累，用过去分词 tired 作定语。", 2, "ing_vs_ed"))
    out.append(choice(
        "IT-PTP-07", "选出正确的形式填空。", "Don't touch the ___ water.",
        [("a", "boiled"), ("b", "boiling"), ("c", "boil"), ("d", "boils")], ["b"],
        "正在沸腾的水用 boiling water；boiled water 是烧开过的水（可能是凉的）。", 3, "attributive"))
    out.append(fill(
        "IT-PTP-08", "用括号里词的正确形式填空。",
        "The {{b1}} leaves on the ground were swept away.", "fallen", "fall",
        "叶子已经落下，动作完成，用过去分词 fallen。", 3, "attributive"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-PTP-09", "句中有一处分词形式错误，改正它。", "I found the door locking.",
        "locking", "locked",
        "门是被锁上的，宾补要用过去分词 locked。", 2, "object_complement"))
    out.append(error_fix(
        "IT-PTP-10", "句中有一处分词形式错误，改正它。", "The girl is very interesting in music.",
        "interesting", "interested",
        "人“对……感兴趣”用 be interested in，不能用 -ing。", 2, "ing_vs_ed"))
    out.append(error_fix(
        "IT-PTP-11", "句中有一处分词形式错误，改正它。", "She looked worrying about the exam.",
        "worrying", "worried",
        "主语 she 自己担心，表语用 -ed：worried。", 3, "ing_vs_ed"))
    out.append(error_fix(
        "IT-PTP-12", "句中有一处分词形式错误，改正它。", "The window breaking by the boy was repaired.",
        "breaking", "broken",
        "窗户是被打破的，被动含义用 broken 作后置定语。", 3, "attributive"))
    out.append(error_fix(
        "IT-PTP-13", "句中有一处分词形式错误，改正它。", "He had his hair cutting yesterday.",
        "cutting", "cut",
        "have sth done 表示“让某事被做”，用过去分词 cut。", 4, "have_done"))

    out.append(build_sentence(
        "IT-PTP-14", "把词块排成一句通顺的英文。",
        [("t1", "standing"), ("t2", "is"), ("t3", "The"), ("t4", "boy"),
         ("t5", "my"), ("t6", "brother"), ("t7", "stands")],
        ["t3", "t4", "t1", "t2", "t5", "t6"],
        "站在那里的那个男孩是我弟弟。",
        "分词短语 standing 作后置定语；stands 是干扰项。", 2, "attributive"))
    out.append(build_sentence(
        "IT-PTP-15", "把词块排成一句通顺的英文。",
        [("t1", "singing"), ("t2", "I"), ("t3", "him"), ("t4", "heard"),
         ("t5", "room"), ("t6", "the"), ("t7", "in")],
        ["t2", "t4", "t3", "t1", "t7", "t6", "t5"],
        "我听见他在房间里唱歌。",
        "hear sb doing sth，宾补用现在分词 singing。", 3, "object_complement"))
    out.append(build_sentence(
        "IT-PTP-16", "把词块排成一句通顺的英文。",
        [("t1", "children"), ("t2", "ran"), ("t3", "The"), ("t4", "excited"),
         ("t5", "out"), ("t6", "exciting")],
        ["t3", "t4", "t1", "t2", "t5"],
        "兴奋的孩子们跑了出去。",
        "孩子自己兴奋用 excited；exciting 是干扰项。", 2, "ing_vs_ed"))

    # ---- apply：从句简化、宾补与固定结构（6）----
    out.append(transform(
        "IT-PTP-17", "用分词短语简化定语从句，句意不变。",
        "The man who is standing at the gate is my uncle.", "把定语从句简化成分词短语",
        ["The man standing at the gate is my uncle."],
        "who is standing → standing，现在分词短语后置作定语。", 3, "clause_reduction"))
    out.append(transform(
        "IT-PTP-18", "用分词短语简化原因状语从句，句意不变。",
        "Because he was tired, he went to bed early.", "把原因状语从句简化成分词短语",
        ["Being tired, he went to bed early.", "Tired, he went to bed early."],
        "Because he was tired → Being tired；系表结构也可直接留 tired。", 4, "clause_reduction"))
    out.append(fill(
        "IT-PTP-19", "用括号里词的正确形式填空。",
        "I had my computer {{b1}} last week.", "repaired", "repair",
        "have sth done：让电脑被修，用过去分词 repaired。", 3, "have_done"))
    out.append(fill(
        "IT-PTP-20", "用括号里词的正确形式填空。",
        "We saw the boy {{b1}} the road when the accident happened.", "crossing", "cross",
        "看见正在过马路，用现在分词 crossing 作宾补。", 3, "object_complement"))
    out.append(choice(
        "IT-PTP-21", "选出正确的形式填空。", "___ from the moon, the earth looks like a blue ball.",
        [("a", "Seeing"), ("b", "Seen"), ("c", "To see"), ("d", "See")], ["b"],
        "地球是“被看”的，用过去分词 Seen；Seeing 会造成悬垂分词。", 4, "dangling"))
    out.append(transform(
        "IT-PTP-22", "用分词改写宾语从句，句意不变。",
        "I found that the room was cleaned.", "用“find + 宾语 + 宾补”改写",
        ["I found the room cleaned."],
        "that 从句改成宾补结构，被动含义用过去分词 cleaned。", 4, "object_complement"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-PTP-23", "选出正确的形式填空。", "The ___ news made us ___.",
        [("a", "exciting; excited"), ("b", "excited; exciting"),
         ("c", "exciting; exciting"), ("d", "excited; excited")], ["a"],
        "news 令人兴奋用 exciting；us 感到兴奋用 excited。", 4, "ing_vs_ed"))
    out.append(error_fix(
        "IT-PTP-24", "句中有一处分词形式错误，改正它。", "The girl dressing in red is my sister.",
        "dressing", "dressed",
        "be dressed in 表示穿着，定语用过去分词 dressed。", 4, "attributive"))
    out.append(translate(
        "IT-PTP-25", "翻译成英文，用分词作定语。", "站在门口的那个男孩是我的弟弟。",
        ["The boy standing at the door is my brother."],
        ["standing"], ["stands", "who"],
        "“站着的”用现在分词 standing 后置作定语。", 4, "attributive"))
    out.append(translate(
        "IT-PTP-26", "翻译成英文，用 have sth done。", "我昨天理了发。",
        ["I had my hair cut yesterday."],
        ["cut"], ["cutting", "cutted"],
        "have sth done：I had my hair cut。", 4, "have_done"))
    out.append(choice(
        "IT-PTP-27", "选出正确的形式填空。", "He kept the door ___ all night.",
        [("a", "locking"), ("b", "locked"), ("c", "lock"), ("d", "to lock")], ["b"],
        "门处于被锁的状态，宾补用过去分词 locked。", 5, "object_complement"))
    out.append(choice(
        "IT-PTP-28", "选出正确的形式填空。", "___ in 2001, the school has trained many teachers.",
        [("a", "Founded"), ("b", "Founding"), ("c", "To found"), ("d", "Found")], ["a"],
        "学校是“被创办”的，用过去分词 Founded 作状语。", 5, "dangling"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-PTP-1": ("teach", 1, "规则讲解：分词两种形式、-ing/-ed、从句简化", []),
        "L-PTP-2": ("drill", 2, "-ing 与 -ed 的基本选择", ids[0:8]),
        "L-PTP-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-PTP-4": ("apply", 4, "从句简化、宾补与 have sth done", ids[16:22]),
        "L-PTP-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-PTP-2", "L-PTP-3", "L-PTP-4"], "min_stars": 1,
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
        "code": "PARTICIPLE-DOING-DONE",
        "title": "分词",
        "stage": "senior",
        "cefr": "B1",
        "grade": "九年级—高一",
        "category": "nonfinite",
        "summary": "doing / done 作定语、表语、宾补与状语，区分 -ing 与 -ed，掌握从句简化与 have sth done。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-participle",
        "source_ref": "chapter-06",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-PARTICIPLE-LIVE",
            "title": "分词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-participle（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-PARTICIPLE", "title": "Unit 6 非谓语：分词", "order": 6,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.participle.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
