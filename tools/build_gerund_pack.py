"""生成「动名词」语法点的完整 pack（1 点 / 5 关 / 28 题）。

和 G-INFINITIVE 的分工：这一点只做 doing 作名词的用法（主语/宾语/介词宾语/固定搭配），
以及 remember / forget / stop / try 后 doing 与 to do 的意义差别。
不重复不定式的六大成分，避免两个点题目同质。

    python3 build_gerund_pack.py --out ../pack.gerund.live.json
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

POINT_ID = "G-GERUND"
EK = "error_kind:gerund"

TEACH_CARDS = [
    {
        "title": "动名词就是把动作当名词用",
        "body_md": "`doing` 保留动词特征（可以带宾语），但整体起名词作用，能做：\n\n"
        "- **主语**：Swimming is good exercise. / Getting up early is healthy.\n"
        "- **宾语**：I enjoy listening to music.\n"
        "- **表语**：My hobby is collecting stamps.\n"
        "- **介词宾语**：She is good at singing.\n\n"
        "主语较长时常用形式主语：It's no use arguing with him. / It is no good staying up late.",
        "examples": [
            {"en": "Swimming is my favourite sport.", "zh": "游泳是我最喜欢的运动。"},
            {"en": "My hobby is collecting stamps.", "zh": "我的爱好是集邮。"},
            {"en": "It's no use arguing with him.", "zh": "和他争论没有用。"},
        ],
        "pitfall": "动名词作主语时谓语用单数：Swimming is…，不是 are。",
    },
    {
        "title": "介词后面只能是 doing",
        "body_md": "介词（at / in / on / for / of / about / without / after / before）后面接动词时，必须用 doing：\n\n"
        "- be good at **singing**\n"
        "- be interested in **learning** English\n"
        "- thank you for **helping** me\n"
        "- without **saying** a word\n\n"
        "**重点陷阱**：`look forward to`、`be used to`、`pay attention to` 里的 to 是介词，不是不定式符号，后面同样接 doing。\n"
        "I'm looking forward to **seeing** you. / I'm used to **getting** up early.",
        "examples": [
            {"en": "She is good at singing.", "zh": "她擅长唱歌。"},
            {"en": "I'm looking forward to seeing you.", "zh": "我期待见到你。"},
            {"en": "I'm used to getting up early.", "zh": "我习惯早起。"},
        ],
        "pitfall": "look forward to see you 是最典型的错误：to 后面必须是 seeing。",
    },
    {
        "title": "doing 还是 to do：四个意义会变的动词",
        "body_md": "大多数动词后接哪种形式是固定的（enjoy / finish / mind / keep + doing；decide / hope / want + to do）。\n"
        "但有四个动词，两种形式都对，意思不同：\n\n"
        "| 动词 | + doing | + to do |\n"
        "|---|---|---|\n"
        "| remember | 记得做过 | 记得去做 |\n"
        "| forget | 忘了做过 | 忘了去做 |\n"
        "| stop | 停止做某事 | 停下来去做另一件事 |\n"
        "| try | 试着做（看效果） | 努力去做（尽力） |\n\n"
        "判断靠语境：I remember locking the door.（我记得锁过门）/ Remember to lock the door.（记得去锁门）",
        "examples": [
            {"en": "I remember locking the door.", "zh": "我记得锁过门。"},
            {"en": "Remember to lock the door.", "zh": "记得去锁门。"},
            {"en": "He stopped smoking.", "zh": "他戒烟了。"},
        ],
        "pitfall": "只看动词不看语境，会把 remember doing 和 remember to do 判成同一个意思。",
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

    # ---- drill 1：doing 作名词与介词宾语（8）----
    out.append(choice(
        "IT-GER-01", "选出正确的形式填空。", "___ is my favourite sport.",
        [("a", "Swimming"), ("b", "Swim"), ("c", "Swam"), ("d", "Swims")], ["a"],
        "动名词 Swimming 作主语，谓语用单数 is。", 1, "subject_gerund"))
    out.append(choice(
        "IT-GER-02", "选出正确的形式填空。", "I enjoy ___ to music.",
        [("a", "listen"), ("b", "listening"), ("c", "to listen"), ("d", "listened")], ["b"],
        "enjoy 后只接动名词：enjoy doing。", 1, "object_gerund"))
    out.append(choice(
        "IT-GER-03", "选出正确的形式填空。", "She is good at ___.",
        [("a", "sing"), ("b", "singing"), ("c", "to sing"), ("d", "sang")], ["b"],
        "at 是介词，后面用动名词 singing。", 2, "preposition_gerund"))
    out.append(choice(
        "IT-GER-04", "选出正确的形式填空。", "Would you mind ___ the window?",
        [("a", "open"), ("b", "opening"), ("c", "to open"), ("d", "opened")], ["b"],
        "mind 后接动名词：mind doing sth。", 2, "verb_only_gerund"))
    out.append(choice(
        "IT-GER-05", "选出正确的形式填空。", "Thank you for ___ me.",
        [("a", "help"), ("b", "helping"), ("c", "to help"), ("d", "helped")], ["b"],
        "for 是介词，后面用 helping；thank you for doing 是固定说法。", 2, "preposition_gerund"))

    out.append(fill(
        "IT-GER-06", "用括号里词的正确形式填空。",
        "My hobby is {{b1}} stamps.", "collecting", "collect",
        "动名词作表语，说明 hobby 的内容：collecting stamps。", 2, "predicative_gerund"))
    out.append(fill(
        "IT-GER-07", "用括号里词的正确形式填空。",
        "He kept {{b1}} questions in class.", "asking", "ask",
        "keep doing sth 表示反复做，后接动名词。", 2, "verb_only_gerund"))
    out.append(fill(
        "IT-GER-08", "用括号里词的正确形式填空。",
        "She is interested in {{b1}} English.", "learning", "learn",
        "in 是介词，后面用动名词 learning。", 2, "preposition_gerund"))

    # ---- drill 2：改错 + 拼句（8）----
    out.append(error_fix(
        "IT-GER-09", "句中有一处动词形式错误，改正它。", "I enjoy to listen to music.",
        "to listen", "listening",
        "enjoy 后只接动名词，不能接不定式。", 1, "object_gerund"))
    out.append(error_fix(
        "IT-GER-10", "句中有一处动词形式错误，改正它。", "She is good at sing.",
        "sing", "singing",
        "介词 at 后面必须用动名词 singing。", 2, "preposition_gerund"))
    out.append(error_fix(
        "IT-GER-11", "句中有一处动词形式错误，改正它。", "Would you mind to open the window?",
        "to open", "opening",
        "mind 后接动名词：mind opening the window。", 2, "verb_only_gerund"))
    out.append(error_fix(
        "IT-GER-12", "句中有一处动词形式错误，改正它。", "He finished to read the book.",
        "to read", "reading",
        "finish 后接动名词：finish doing。", 2, "verb_only_gerund"))
    out.append(error_fix(
        "IT-GER-13", "句中有一处动词形式错误，改正它。", "I look forward to see you.",
        "see", "seeing",
        "look forward to 里的 to 是介词，后面用 seeing。", 4, "preposition_to"))

    out.append(build_sentence(
        "IT-GER-14", "把词块排成一句通顺的英文。",
        [("t1", "is"), ("t2", "Swimming"), ("t3", "favourite"),
         ("t4", "my"), ("t5", "sport"), ("t6", "Swim")],
        ["t2", "t1", "t4", "t3", "t5"],
        "游泳是我最喜欢的运动。",
        "动名词作主语用 Swimming；Swim 是干扰项。", 2, "subject_gerund"))
    out.append(build_sentence(
        "IT-GER-15", "把词块排成一句通顺的英文。",
        [("t1", "listening"), ("t2", "enjoy"), ("t3", "I"),
         ("t4", "music"), ("t5", "to"), ("t6", "to listen")],
        ["t3", "t2", "t1", "t5", "t4"],
        "我喜欢听音乐。",
        "enjoy doing；to listen 是干扰项。", 2, "object_gerund"))
    out.append(build_sentence(
        "IT-GER-16", "把词块排成一句通顺的英文。",
        [("t1", "good"), ("t2", "is"), ("t3", "She"), ("t4", "at"),
         ("t5", "singing"), ("t6", "sing")],
        ["t3", "t2", "t1", "t4", "t5"],
        "她擅长唱歌。",
        "at 后接动名词 singing；sing 是干扰项。", 2, "preposition_gerund"))

    # ---- apply：固定搭配与意义辨析（6）----
    out.append(fill(
        "IT-GER-17", "用括号里词的正确形式填空。",
        "Would you mind {{b1}} the door?", "closing", "close",
        "mind doing sth，用动名词 closing。", 2, "verb_only_gerund"))
    out.append(fill(
        "IT-GER-18", "用括号里词的正确形式填空。",
        "I can't help {{b1}} when I see the photo.", "laughing", "laugh",
        "can't help doing sth 表示忍不住做某事。", 3, "fixed_pattern"))
    out.append(fill(
        "IT-GER-19", "用括号里词的正确形式填空。",
        "It's no use {{b1}} with him.", "arguing", "argue",
        "It's no use doing sth，用动名词作真正主语。", 3, "subject_gerund"))
    out.append(fill(
        "IT-GER-20", "用括号里词的正确形式填空。",
        "I'm used to {{b1}} up early.", "getting", "get",
        "be used to 里的 to 是介词，后接动名词 getting。", 4, "preposition_to"))

    out.append(transform(
        "IT-GER-21", "用动名词改写句子，句意不变。",
        "He remembers that he locked the door.", "用动名词改写",
        ["He remembers locking the door."],
        "remember + that 从句 可改写为 remember doing，表示记得做过。", 4, "meaning_shift"))
    out.append(transform(
        "IT-GER-22", "用动名词改写句子，句意不变。",
        "To get up early is good for you.", "用动名词作主语改写",
        ["Getting up early is good for you."],
        "不定式作主语可换成动名词作主语，谓语仍用单数 is。", 3, "subject_gerund"))

    # ---- boss：综合（6）----
    out.append(choice(
        "IT-GER-23", "选出正确的形式填空。", "Remember ___ the door when you leave.",
        [("a", "to lock"), ("b", "locking"), ("c", "locked"), ("d", "lock")], ["a"],
        "remember to do 表示“记得去做”，动作还没发生。", 4, "meaning_shift"))
    out.append(choice(
        "IT-GER-24", "选出正确的形式填空。", "I remember ___ the door, so it's safe now.",
        [("a", "to lock"), ("b", "locking"), ("c", "locked"), ("d", "lock")], ["b"],
        "remember doing 表示“记得做过”，动作已发生。", 4, "meaning_shift"))
    out.append(choice(
        "IT-GER-25", "选出正确的形式填空。", "He stopped ___ a rest because he was tired.",
        [("a", "having"), ("b", "to have"), ("c", "had"), ("d", "have")], ["b"],
        "stop to do 表示停下来去做另一件事；stop doing 才是停止做某事。", 5, "meaning_shift"))
    out.append(error_fix(
        "IT-GER-26", "句中有一处动词形式错误，改正它。", "I'm used to get up early.",
        "get", "getting",
        "be used to 的 to 是介词，后接动名词 getting。", 5, "preposition_to"))
    out.append(translate(
        "IT-GER-27", "翻译成英文，注意动名词。", "我喜欢听音乐。",
        ["I enjoy listening to music."],
        ["listening"], ["to listen"],
        "enjoy 后接动名词 listening。", 3, "object_gerund"))
    out.append(translate(
        "IT-GER-28", "翻译成英文，注意介词后的形式。", "谢谢你帮我。",
        ["Thank you for helping me."],
        ["helping"], ["to help"],
        "thank you for doing sth，for 后接动名词。", 3, "preposition_gerund"))

    return out


def levels(ids: list[str]) -> list[dict]:
    groups = {
        "L-GER-1": ("teach", 1, "规则讲解：doing 作名词、介词后、意义辨析", []),
        "L-GER-2": ("drill", 2, "doing 作主语/宾语/介词宾语", ids[0:8]),
        "L-GER-3": ("drill", 3, "改错与拼句", ids[8:16]),
        "L-GER-4": ("apply", 4, "固定搭配与改写", ids[16:22]),
        "L-GER-5": ("boss", 5, "综合闯关", ids[22:28]),
    }
    out = []
    for lid, (kind, order, title, item_ids) in groups.items():
        lv = {"id": lid, "point_id": POINT_ID, "order": order,
              "kind": kind, "title": title, "item_ids": item_ids}
        if kind == "boss":
            lv["unlock_requires"] = {
                "level_ids": ["L-GER-2", "L-GER-3", "L-GER-4"], "min_stars": 1,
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
        "code": "GERUND-DOING",
        "title": "动名词",
        "stage": "senior",
        "cefr": "B1",
        "grade": "八年级下—九年级",
        "category": "nonfinite",
        "summary": "doing 作名词、介词后必用 doing，辨析 remember/stop 等双义动词。",
        "prerequisites": [],
        "teach_cards": TEACH_CARDS,
        "level_ids": [lv["id"] for lv in lvs],
        "legacy_id": "grammar-gerund",
        "source_ref": "chapter-05",
        "is_exam_key": True,
        "status": "live",
    }
    return {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-GERUND-LIVE",
            "title": "动名词（1 点 / 5 关 / 28 题）",
            "edition": "拆分自 grammar_knowledge.json 的 grammar-gerund（chapter-06）",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": RULES,
        "units": [{"id": "U-GERUND", "title": "Unit 7 非谓语：动名词", "order": 7,
                   "point_ids": [POINT_ID]}],
        "points": [point],
        "levels": lvs,
        "items": its,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.gerund.live.json")))
    args = ap.parse_args()
    pack = build()
    Path(args.out).write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8")
    print(f"written {args.out}")


if __name__ == "__main__":
    main()
