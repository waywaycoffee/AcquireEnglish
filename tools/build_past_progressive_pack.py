"""过去进行时（G-PAST-PROGRESSIVE）题包：1 点 / 5 关 / 28 题。"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PAST-PROGRESSIVE"
b = Builder(POINT_ID, "error_kind:tense_past_progressive")

CARDS = [
    {
        "title": "过去进行时 = was / were + doing：那一刻正在做",
        "body_md": "结构：**was / were + 动词 -ing**（I / he / she / it 用 was，you / we / they 用 were）。\n\n"
        "它讲的是**过去某个时间点正在进行的动作**：\n"
        "- **At eight last night** I **was doing** my homework.\n"
        "- **At this time yesterday** they **were playing** football.\n"
        "- **When I saw him**, he **was listening** to music.\n\n"
        "**标志词**：at eight last night、at that time、at this time yesterday、"
        "then、when + 一般过去时。\n\n"
        "**和一般过去时的区别**\n"
        "- 一般过去时讲**做完了/发生了**：I **read** a book last night.\n"
        "- 过去进行时讲**当时正在做**：I **was reading** at eight last night.",
        "examples": [
            {"en": "At eight last night I was doing my homework.", "zh": "昨晚八点我正在写作业。"},
            {"en": "They were playing football at this time yesterday.", "zh": "昨天这个时候他们正在踢足球。"},
            {"en": "When I saw him, he was listening to music.", "zh": "我看见他时，他正在听音乐。"},
        ],
        "pitfall": "was/were 的选择只看主语，与动作无关；~~They was playing~~ 是错的。",
    },
    {
        "title": "when 与 while 的搭配",
        "body_md": "**while** 后面通常接**进行时**（强调“在……的过程中”）：\n"
        "- **While she was cooking**, the phone rang.\n"
        "- **While I was walking** home, I met Tom.\n\n"
        "**when** 后面常接**一般过去时**（一个突然发生的动作）：\n"
        "- I was doing my homework **when the lights went out**.\n"
        "- **When the teacher came in**, the students were talking.\n\n"
        "**一句话记住**：长动作（进行时）配短动作（一般过去时）。\n"
        "- 长：was cooking / were playing；短：rang / came in / went out\n\n"
        "**两个动作同时进行**时两边都可以用过去进行时：\n"
        "- While I **was reading**, she **was writing**.",
        "examples": [
            {"en": "While she was cooking, the phone rang.", "zh": "她做饭时电话响了。"},
            {"en": "I was doing my homework when the lights went out.", "zh": "我正在写作业，灯突然灭了。"},
            {"en": "While I was reading, she was writing.", "zh": "我看书的时候她在写字。"},
        ],
        "pitfall": "while 后面不接一般过去时的瞬间动作：~~While the phone rang~~ 不自然。",
    },
    {
        "title": "否定、疑问与常见错误",
        "body_md": "**否定**：was / were 后面加 not\n"
        "- He **wasn't sleeping** at that time.\n"
        "- They **weren't playing** games.\n\n"
        "**疑问**：was / were 提到句首\n"
        "- **Was** it raining when you went out?\n"
        "- **What were** you doing at nine yesterday?\n\n"
        "**三个高频错误**\n"
        "1. 只写 doing 不写 was/were：~~I doing my homework.~~\n"
        "2. was/were 用错：~~They was playing.~~\n"
        "3. 疑问句语序没倒：~~What you were doing?~~",
        "examples": [
            {"en": "He wasn't sleeping at that time.", "zh": "他当时没在睡觉。"},
            {"en": "Was it raining when you went out?", "zh": "你出门时在下雨吗？"},
            {"en": "What were you doing at nine yesterday?", "zh": "昨天九点你在做什么？"},
        ],
        "pitfall": "疑问句里 was/were 必须在主语前面，别借 did。",
    },
]

items = []
items.append(b.choice("IT-PPA-01", "选出正确的形式。",
                      "I ___ my homework at eight last night.",
                      [("a", "did"), ("b", "was doing"), ("c", "do"), ("d", "am doing")],
                      ["b"], "过去某时间点正在做 → was doing。", 2, "basic"))
items.append(b.fill("IT-PPA-02", "用括号里的词的正确形式填空。",
                    "They {{b1}} football at this time yesterday.", "were playing", "(play)",
                    "they 用 were + playing。", 2, "basic"))
items.append(b.choice("IT-PPA-03", "选出正确的形式。",
                      "While she ___ dinner, the phone rang.",
                      [("a", "cooked"), ("b", "was cooking"), ("c", "cooks"), ("d", "is cooking")],
                      ["b"], "while 引导的长动作，用过去进行时。", 3, "while"))
items.append(b.choice("IT-PPA-04", "选出正确的形式。",
                      "When I saw him, he ___ to music.",
                      [("a", "listened"), ("b", "was listening"), ("c", "listens"), ("d", "listen")],
                      ["b"], "看见他时他正在听音乐。", 2, "when"))
items.append(b.fill("IT-PPA-05", "用括号里的词的正确形式填空。",
                    "It {{b1}} when we left home.", "was raining", "(rain)",
                    "it 用 was + raining。", 2, "basic"))
items.append(b.choice("IT-PPA-06", "选出正确的形式。", "What ___ you doing at nine yesterday?",
                      [("a", "were"), ("b", "was"), ("c", "are"), ("d", "did")],
                      ["a"], "you 对应 were，且疑问句语序已倒。", 2, "question"))
items.append(b.fill("IT-PPA-07", "用括号里的词的正确形式填空。",
                    "He {{b1}} at that time.", "wasn't sleeping", "(not sleep)",
                    "否定：was + not + -ing。", 2, "negative"))
items.append(b.choice("IT-PPA-08", "选出正确的形式。",
                      "The students ___ when the teacher came in.",
                      [("a", "talked"), ("b", "were talking"), ("c", "talk"), ("d", "are talking")],
                      ["b"], "老师进来时他们正在讲话。", 3, "when"))

items.append(b.error_fix("IT-PPA-09", "句中有一处形式错误，改正它。",
                         "I was do my homework at eight.", "do", "doing",
                         "was 后面必须是 -ing。", 2, "basic"))
items.append(b.error_fix("IT-PPA-10", "句中有一处主谓一致错误，改正它。",
                         "They was playing football.", "was", "were",
                         "they 对应 were。", 2, "agreement"))
items.append(b.error_fix("IT-PPA-11", "句中有一处主谓一致错误，改正它。",
                         "She were reading a book.", "were", "was",
                         "she 对应 was。", 2, "agreement"))
items.append(b.error_fix("IT-PPA-12", "句中有一处语序错误，改正它。",
                         "What you were doing at that time?", "you were", "were you",
                         "疑问句要把 were 提到主语前。", 3, "question"))
items.append(b.error_fix("IT-PPA-13", "句中有一处形式错误，改正它。",
                         "He wasn't sleep at that time.", "sleep", "sleeping",
                         "wasn't 后面接 -ing。", 2, "negative"))

items.append(b.build("IT-PPA-14", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "was"), ("t3", "watching"), ("t4", "TV"),
                      ("t5", "at"), ("t6", "eight"), ("t7", "last"), ("t8", "night"),
                      ("t9", "watch")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
                     "昨晚八点我正在看电视。", "was + watching。", 3, "basic"))
items.append(b.build("IT-PPA-15", "把词块排成一句通顺的英文。",
                     [("t1", "They"), ("t2", "were"), ("t3", "playing"),
                      ("t4", "basketball"), ("t5", "then"), ("t6", "played")],
                     ["t1", "t2", "t3", "t4", "t5"],
                     "他们当时正在打篮球。", "were + playing。", 2, "basic"))
items.append(b.build("IT-PPA-16", "把词块排成一句通顺的英文。",
                     [("t1", "My"), ("t2", "mother"), ("t3", "was"), ("t4", "cooking"),
                      ("t5", "when"), ("t6", "I"), ("t7", "got"), ("t8", "home"),
                      ("t9", "cooked")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
                     "我到家时妈妈正在做饭。", "长动作用过去进行时，短动作用一般过去时。", 4, "when"))

items.append(b.transform("IT-PPA-17", "改成过去进行时（时间状语改为 at eight last night）。",
                         "She read a book last night.", "改成过去进行时",
                         ["She was reading a book at eight last night."],
                         "read → was reading。", 4, "transform"))
items.append(b.transform("IT-PPA-18", "把句子改成否定句。",
                         "They were playing games.", "改成否定句",
                         ["They weren't playing games.", "They were not playing games."],
                         "were 后面加 not。", 2, "negative"))
items.append(b.fill("IT-PPA-19", "用括号里的词的正确形式填空。",
                    "While I {{b1}} home, I met Tom.", "was walking", "(walk)",
                    "while 引导的长动作。", 3, "while"))
items.append(b.choice("IT-PPA-20", "选出正确的形式。",
                      "He ___ when the accident happened.",
                      [("a", "drove"), ("b", "was driving"), ("c", "drives"), ("d", "drive")],
                      ["b"], "事故发生时他正在开车。", 3, "when"))
items.append(b.choice("IT-PPA-21", "选出正确的形式。", "___ it raining when you went out?",
                      [("a", "Was"), ("b", "Were"), ("c", "Is"), ("d", "Did")],
                      ["a"], "it 对应 was，疑问句已倒装。", 2, "question"))
items.append(b.translate("IT-PPA-22", "翻译成英文。", "那时他正在写作业。",
                         ["He was doing his homework then."],
                         ["was doing"], ["did his homework then"],
                         "过去某时间正在做 → was doing。", 3, "translate"))

items.append(b.choice("IT-PPA-23", "选出正确的形式。",
                      "At this time yesterday, we ___ in the library.",
                      [("a", "read"), ("b", "were reading"), ("c", "are reading"), ("d", "reads")],
                      ["b"], "at this time yesterday 提示过去进行时。", 3, "basic"))
items.append(b.error_fix("IT-PPA-24", "句中有一处主谓一致错误，改正它。",
                         "When the teacher came in, the students was talking.",
                         "was", "were", "students 是复数，用 were。", 3, "agreement"))
items.append(b.translate("IT-PPA-25", "翻译成英文。", "昨天晚上九点我正在洗澡。",
                         ["I was taking a shower at nine last night."],
                         ["was taking"], ["took a shower at nine"],
                         "过去某时间正在做 → was taking。", 4, "translate"))
items.append(b.fill("IT-PPA-26", "用括号里的词的正确形式填空。",
                    "The children {{b1}} when it began to rain.", "were playing", "(play)",
                    "孩子们当时正在玩。", 3, "when"))
items.append(b.choice("IT-PPA-27", "选出正确的形式。", "What ___ she doing at that moment?",
                      [("a", "was"), ("b", "were"), ("c", "is"), ("d", "did")],
                      ["a"], "she 对应 was。", 2, "question"))
items.append(b.error_fix("IT-PPA-28", "句中有一处形式错误，改正它。",
                         "I was watched TV at that time.", "watched", "watching",
                         "was 后面接 -ing。", 2, "basic"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.past_progressive.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PAST-PROGRESSIVE", title="过去进行时",
        stage="junior", cefr="A2", grade="八年级下", category="tense",
        summary="was/were + doing、when 与 while 的搭配、否定与疑问、与一般过去时的区别。",
        legacy_id="grammar-past-progressive", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PPA",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PAST-PROGRESSIVE-LIVE",
        pack_title="过去进行时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：过去进行时", out=Path(args.out))
