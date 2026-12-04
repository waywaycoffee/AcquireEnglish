"""一般过去时（G-PAST-SIMPLE）题包：1 点 / 5 关 / 28 题。

原来的骨架版只有 4 关 8 题，这里按统一标准补齐。
"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PAST-SIMPLE"
b = Builder(POINT_ID, "error_kind:tense_past_simple")

CARDS = [
    {
        "title": "一般过去时：过去某个时间发生的事",
        "body_md": "**结构**：主语 + 动词过去式（不分人称，全部一样）。\n"
        "- I **went** there yesterday.  She **went** there yesterday.\n\n"
        "**be 动词**：I / he / she / it **was**，you / we / they **were**\n"
        "- He **was** tired.  They **were** happy.\n\n"
        "**规则动词 -ed**：work → worked，play → played，watch → watched\n"
        "**不规则动词要背**：go → went，see → saw，have → had，do → did，"
        "eat → ate，take → took，buy → bought，come → came，get → got，"
        "write → wrote，read → read（同形），put → put（同形）。",
        "examples": [
            {"en": "I went to the park yesterday.", "zh": "昨天我去了公园。"},
            {"en": "She was ill last week.", "zh": "上周她生病了。"},
            {"en": "We played football after school.", "zh": "放学后我们踢了足球。"},
        ],
        "pitfall": "过去式后面不再加 -ed：~~He wented~~ 不存在，went 本身就是过去式。",
    },
    {
        "title": "否定与疑问：did 出场，动词回原形",
        "body_md": "**否定**：didn't + 动词原形\n"
        "- I **didn't go** to school yesterday.（不是 didn't went）\n\n"
        "**疑问**：Did + 主语 + 动词原形\n"
        "- **Did** you **see** him? — Yes, I did. / No, I didn't.\n"
        "- **Where did** you **go** last night?\n\n"
        "**be 动词不借 did**：\n"
        "- He **wasn't** at home.  **Was** he at home?\n"
        "- ~~He didn't was at home.~~ ✘",
        "examples": [
            {"en": "I didn't go to school yesterday.", "zh": "昨天我没去上学。"},
            {"en": "Did you see him?", "zh": "你见到他了吗？"},
            {"en": "Was he at home?", "zh": "他在家吗？"},
        ],
        "pitfall": "did / didn't 后面必须是原形：Did you saw it? 是错的。",
    },
    {
        "title": "时间标志和 -ed 的拼写规则",
        "body_md": "**高频时间标志**：yesterday、last night / week / year、ago（two days ago）、"
        "in 2010、just now、when I was young。\n\n"
        "**-ed 拼写四规则**\n"
        "1. 一般加 -ed：play → played\n"
        "2. 以 e 结尾只加 -d：live → lived\n"
        "3. 辅音 + y，变 y 为 i 加 -ed：study → studied，carry → carried\n"
        "4. 重读闭音节双写末尾字母：stop → stopped，plan → planned\n\n"
        "**used to do** 表示过去的习惯：I **used to** play the piano.（以前常弹）\n\n"
        "注意：**一般过去时不和 now / every day 这类现在时间词连用**。",
        "examples": [
            {"en": "I studied English two years ago.", "zh": "两年前我学过英语。"},
            {"en": "He stopped the car.", "zh": "他停下了车。"},
            {"en": "I used to play the piano.", "zh": "我以前常弹钢琴。"},
        ],
        "pitfall": "study 的过去式是 studied，不是 studyed；stop 是 stopped，不是 stoped。",
    },
]

items = []
items.append(b.choice("IT-PA-01", "选出正确的形式。", "I ___ to the park yesterday.",
                      [("a", "go"), ("b", "went"), ("c", "goes"), ("d", "going")],
                      ["b"], "yesterday 提示过去，go → went。", 1, "irregular"))
items.append(b.choice("IT-PA-02", "选出正确的形式。", "They ___ happy at the party.",
                      [("a", "was"), ("b", "were"), ("c", "are"), ("d", "is")],
                      ["b"], "they 用 were。", 1, "be"))
items.append(b.fill("IT-PA-03", "用括号里的词的正确形式填空。",
                    "She {{b1}} TV last night.", "watched", "(watch)",
                    "规则动词加 -ed。", 2, "regular"))
items.append(b.choice("IT-PA-04", "选出正确的形式。", "___ you see him yesterday?",
                      [("a", "Do"), ("b", "Did"), ("c", "Was"), ("d", "Were")],
                      ["b"], "过去疑问借 Did。", 2, "question"))
items.append(b.choice("IT-PA-05", "选出正确的形式。", "He ___ come to school yesterday.",
                      [("a", "didn't"), ("b", "doesn't"), ("c", "wasn't"), ("d", "don't")],
                      ["a"], "过去否定用 didn't。", 1, "negative"))
items.append(b.fill("IT-PA-06", "用括号里的词的正确形式填空。",
                    "We {{b1}} a good time last Sunday.", "had", "(have)",
                    "have 的过去式是 had。", 2, "irregular"))
items.append(b.choice("IT-PA-07", "选出正确的形式。", "My father ___ me a bike last year.",
                      [("a", "buy"), ("b", "bought"), ("c", "buys"), ("d", "buying")],
                      ["b"], "buy → bought。", 2, "irregular"))
items.append(b.fill("IT-PA-08", "用括号里的词的正确形式填空。",
                    "He {{b1}} the book two days ago.", "read", "(read)",
                    "read 的过去式同形，仍写 read。", 3, "irregular"))

items.append(b.error_fix("IT-PA-09", "句中有一处形式错误，改正它。",
                         "I didn't went to school yesterday.", "went", "go", "didn't 后面用原形。", 2, "negative"))
items.append(b.error_fix("IT-PA-10", "句中有一处形式错误，改正它。",
                         "Did you saw him last night?", "saw", "see", "Did 后面用原形。", 2, "question"))
items.append(b.error_fix("IT-PA-11", "句中有一处形式错误，改正它。",
                         "She studyed English last year.", "studyed", "studied",
                         "辅音 + y 变 i 加 -ed。", 2, "regular"))
items.append(b.error_fix("IT-PA-12", "句中有一处形式错误，改正它。",
                         "They was at home yesterday.", "was", "were", "they 用 were。", 1, "be"))
items.append(b.error_fix("IT-PA-13", "句中有一处形式错误，改正它。",
                         "He goed to Beijing last week.", "goed", "went", "go 的过去式是 went。", 1, "irregular"))

items.append(b.build("IT-PA-14", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "went"), ("t3", "to"), ("t4", "the"),
                      ("t5", "park"), ("t6", "yesterday"), ("t7", "go")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "昨天我去了公园。", "yesterday → went。", 2, "irregular"))
items.append(b.build("IT-PA-15", "把词块排成一句通顺的英文。",
                     [("t1", "She"), ("t2", "didn't"), ("t3", "come"), ("t4", "to"),
                      ("t5", "school"), ("t6", "came")],
                     ["t1", "t2", "t3", "t4", "t5"],
                     "她昨天没来学校。", "didn't + 原形 come。", 2, "negative"))
items.append(b.build("IT-PA-16", "把词块排成一句通顺的英文。",
                     [("t1", "We"), ("t2", "were"), ("t3", "very"), ("t4", "tired"),
                      ("t5", "last"), ("t6", "night"), ("t7", "was")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "昨晚我们很累。", "we 用 were。", 2, "be"))

items.append(b.transform("IT-PA-17", "改成否定句。",
                         "She went to the zoo yesterday.", "改成否定",
                         ["She didn't go to the zoo yesterday."],
                         "借用 didn't，went 回原形 go。", 3, "negative"))
items.append(b.transform("IT-PA-18", "改成一般疑问句。",
                         "They watched a film last night.", "改成一般疑问句",
                         ["Did they watch a film last night?"],
                         "Did 提前，watched 回原形。", 3, "question"))
items.append(b.transform("IT-PA-19", "用 ago 改写。",
                         "I saw him two days ago.", "保持句意，强调过去",
                         ["I saw him two days ago."],
                         "ago 搭配一般过去时。", 2, "time_marker"))
items.append(b.fill("IT-PA-20", "填入正确的词。",
                    "Where {{b1}} you go last Sunday?", "did", "特殊疑问",
                    "过去特殊疑问用 did。", 3, "question"))
items.append(b.choice("IT-PA-21", "选出正确的形式。",
                      "He ___ in Beijing when he was young.",
                      [("a", "lives"), ("b", "lived"), ("c", "is living"), ("d", "live")],
                      ["b"], "when he was young 是过去。", 2, "time_marker"))
items.append(b.translate("IT-PA-22", "翻译成英文。", "上周末我和朋友踢了足球。",
                         ["I played football with my friends last weekend."],
                         ["played", "last weekend"], ["play football last weekend"],
                         "last weekend → played。", 3, "translate"))

items.append(b.choice("IT-PA-23", "选出正确的形式。",
                      "My mother ___ a cake for my birthday.",
                      [("a", "make"), ("b", "made"), ("c", "makes"), ("d", "making")],
                      ["b"], "生日已过，make → made。", 2, "irregular"))
items.append(b.error_fix("IT-PA-24", "句中有一处形式错误，改正它。",
                         "He didn't was at home yesterday.", "didn't was", "wasn't",
                         "be 动词直接加 not，不借 did。", 3, "be"))
items.append(b.translate("IT-PA-25", "翻译成英文。", "他昨天没做作业。",
                         ["He didn't do his homework yesterday."],
                         ["didn't", "do"], ["didn't did"],
                         "didn't + 原形 do。", 3, "translate"))
items.append(b.fill("IT-PA-26", "用括号里的词的正确形式填空。",
                    "The train {{b1}} at eight o'clock this morning.", "left", "(leave)",
                    "leave 的过去式是 left。", 3, "irregular"))
items.append(b.choice("IT-PA-27", "选出正确的形式。",
                      "I ___ to the cinema last night.",
                      [("a", "go"), ("b", "went"), ("c", "have gone"), ("d", "am going")],
                      ["b"], "last night 用一般过去时。", 2, "time_marker"))
items.append(b.transform("IT-PA-28", "改成一般疑问句。",
                         "She had lunch at school.", "改成一般疑问句",
                         ["Did she have lunch at school?"],
                         "had 借 did 后回原形 have。", 4, "question"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.past_simple.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PAST-SIMPLE", title="一般过去时",
        stage="junior", cefr="A2", grade="初二", category="tense",
        summary="-ed 与不规则过去式、was/were、did 的否定与疑问、过去时间状语。",
        legacy_id="grammar-past-simple", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PA",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PAST-SIMPLE-LIVE",
        pack_title="一般过去时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：一般过去时", out=Path(args.out))
