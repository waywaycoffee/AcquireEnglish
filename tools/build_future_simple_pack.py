"""一般将来时（G-FUTURE-SIMPLE）题包：1 点 / 5 关 / 28 题。"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-FUTURE-SIMPLE"
b = Builder(POINT_ID, "error_kind:tense_future_simple")

CARDS = [
    {
        "title": "两种说法：will do 与 be going to do",
        "body_md": "**1. will + 动词原形**\n"
        "- 临时决定：—The phone is ringing. —I**'ll** answer it.\n"
        "- 预测：I think it **will** rain.\n"
        "- 承诺、意愿：I **will** help you.\n\n"
        "**2. be going to + 动词原形**\n"
        "- 已经计划好：We **are going to** have a picnic next Sunday.\n"
        "- 有明显迹象：Look at the clouds! It **is going to** rain.\n\n"
        "**缩写**：will not = **won't**；I will = **I'll**。\n\n"
        "**注意**：will 后面永远跟原形，不能再加 -s 或 to：\n"
        "- ✔ He will go. / ✘ ~~He will goes.~~ / ✘ ~~He will to go.~~",
        "examples": [
            {"en": "I will call you tomorrow.", "zh": "我明天给你打电话。"},
            {"en": "We are going to have a picnic next Sunday.", "zh": "我们打算下周日去野餐。"},
            {"en": "Look at the clouds! It is going to rain.", "zh": "看那些云！要下雨了。"},
        ],
        "pitfall": "“有明显迹象的预测”用 be going to 更自然；will 用于临时决定和单纯预测。",
    },
    {
        "title": "否定、疑问与常用时间状语",
        "body_md": "**否定**\n"
        "- He **will not (won't)** come.\n"
        "- We **are not going to** stay.\n\n"
        "**疑问**\n"
        "- **Will** you come to my party? — Yes, I will. / No, I won't.\n"
        "- **Are** you **going to** visit her?\n\n"
        "**时间状语**：tomorrow、next week/month/year、in two days、soon、in the future、"
        "this evening、the day after tomorrow。\n\n"
        "**There be 的将来时**：There **will be** a meeting tomorrow.（不能说 ~~There will have~~）",
        "examples": [
            {"en": "He won't come.", "zh": "他不会来。"},
            {"en": "Will you come to my party?", "zh": "你会来我的聚会吗？"},
            {"en": "There will be a meeting tomorrow.", "zh": "明天有个会议。"},
        ],
        "pitfall": "there be 句型的将来时是 there will be，不是 there will have。",
    },
    {
        "title": "主将从现：if / when 从句用现在时",
        "body_md": "时间状语从句和条件状语从句里，**用一般现在时表示将来**，主句才用将来时：\n\n"
        "- **If it rains** tomorrow, we **will stay** at home.\n"
        "- **When he comes** back, I **will tell** him.\n"
        "- **As soon as** she **arrives**, she **will call** you.\n\n"
        "**常见错法**：从句也写 will\n"
        "- ✘ ~~If it will rain, we will stay at home.~~\n"
        "- ✘ ~~I will call you when I will arrive.~~\n\n"
        "**例外**：if 引导宾语从句（“是否”）时可以用将来时：I don't know **if he will come**.",
        "examples": [
            {"en": "If it rains tomorrow, we will stay at home.", "zh": "如果明天下雨，我们就待在家里。"},
            {"en": "I will tell him when he comes back.", "zh": "他回来我就告诉他。"},
            {"en": "I don't know if he will come.", "zh": "我不知道他是否会来。"},
        ],
        "pitfall": "只有 if 引导条件状语从句时才“主将从现”；引导宾语从句（是否）时照常用将来时。",
    },
]

items = []
items.append(b.choice("IT-FU-01", "选出正确的形式。", "I ___ you tomorrow.",
                      [("a", "call"), ("b", "will call"), ("c", "called"), ("d", "calling")],
                      ["b"], "tomorrow 提示将来，用 will + 原形。", 1, "will"))
items.append(b.fill("IT-FU-02", "用括号里的词的正确形式填空。",
                    "She {{b1}} ten years old next year.", "will be", "(be)",
                    "next year → will be。", 1, "will"))
items.append(b.choice("IT-FU-03", "选出正确的形式。", "Look at the clouds! It ___ rain.",
                      [("a", "is going to"), ("b", "will be"), ("c", "rains"), ("d", "rained")],
                      ["a"], "有明显迹象的预测用 be going to。", 2, "going_to"))
items.append(b.choice("IT-FU-04", "选出正确的形式。", "I ___ him the news as soon as I see him.",
                      [("a", "tell"), ("b", "will tell"), ("c", "told"), ("d", "am telling")],
                      ["b"], "主句用将来时，as soon as 从句用现在时。", 3, "main_present"))
items.append(b.fill("IT-FU-05", "用括号里的词的正确形式填空。",
                    "If it {{b1}} tomorrow, we will stay at home.", "rains", "(rain)",
                    "if 条件从句用一般现在时表将来。", 3, "main_present"))
items.append(b.choice("IT-FU-06", "选出正确的形式。", "There ___ a football match next week.",
                      [("a", "will have"), ("b", "will be"), ("c", "is"), ("d", "has")],
                      ["b"], "there be 的将来时：there will be。", 2, "there_be"))
items.append(b.fill("IT-FU-07", "用括号里的词的正确形式填空。",
                    "They {{b1}} to school tomorrow.", "won't go", "(not go)",
                    "will not 缩写为 won't，后接原形。", 2, "negative"))
items.append(b.choice("IT-FU-08", "选出正确的形式。", "___ you come to my party?",
                      [("a", "Do"), ("b", "Will"), ("c", "Are"), ("d", "Did")],
                      ["b"], "将来时疑问句把 will 提前。", 1, "question"))

items.append(b.error_fix("IT-FU-09", "句中有一处时态错误，改正它。",
                         "I will call you when I will arrive.", "will arrive", "arrive",
                         "when 从句用一般现在时表将来。", 4, "main_present"))
items.append(b.error_fix("IT-FU-10", "句中有一处形式错误，改正它。",
                         "She will goes to Beijing next week.", "goes", "go",
                         "will 后面跟动词原形。", 2, "will"))
items.append(b.error_fix("IT-FU-11", "句中有一处形式错误，改正它。",
                         "It will rains tomorrow.", "rains", "rain",
                         "will + 原形。", 2, "will"))
items.append(b.error_fix("IT-FU-12", "句中有一处从句时态错误，改正它。",
                         "If it will rain, we will stay at home.", "will rain", "rains",
                         "if 条件从句用一般现在时。", 4, "main_present"))
items.append(b.error_fix("IT-FU-13", "句中有一处表达不当，改正它。",
                         "Look! The glass will fall.", "will fall", "is going to fall",
                         "有明显迹象时用 be going to。", 4, "going_to"))

items.append(b.build("IT-FU-14", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "will"), ("t3", "go"), ("t4", "to"),
                      ("t5", "Beijing"), ("t6", "tomorrow"), ("t7", "went")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "明天我将去北京。", "will + 原形 go。", 2, "will"))
items.append(b.build("IT-FU-15", "把词块排成一句通顺的英文。",
                     [("t1", "We"), ("t2", "are"), ("t3", "going"), ("t4", "to"),
                      ("t5", "have"), ("t6", "a"), ("t7", "picnic"), ("t8", "next"),
                      ("t9", "Sunday"), ("t10", "will")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
                     "我们打算下周日去野餐。", "be going to + 原形。", 3, "going_to"))
items.append(b.build("IT-FU-16", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "will"), ("t3", "tell"), ("t4", "you"),
                      ("t5", "as"), ("t6", "soon"), ("t7", "as"), ("t8", "he"),
                      ("t9", "arrives"), ("t10", "will arrive")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9"],
                     "他一到我就告诉你。", "主将从现：as soon as he arrives。", 4, "main_present"))

items.append(b.transform("IT-FU-17", "用 will 改写句子。",
                         "They are going to visit the museum.", "改成 will 结构",
                         ["They will visit the museum."],
                         "be going to 可换成 will + 原形。", 3, "transform"))
items.append(b.transform("IT-FU-18", "把句子改成否定句。",
                         "She will finish the work.", "改成否定句",
                         ["She won't finish the work.", "She will not finish the work."],
                         "will not = won't。", 2, "negative"))
items.append(b.fill("IT-FU-19", "用括号里的词的正确形式填空。",
                    "We {{b1}} a test next Monday.", "will have", "(have)",
                    "next Monday → will have。", 2, "will"))
items.append(b.choice("IT-FU-20", "选出正确的连接词。", "___ he comes back, I will tell him.",
                      [("a", "When"), ("b", "While"), ("c", "Before"), ("d", "Until")],
                      ["a"], "when 从句用现在时表将来。", 3, "main_present"))
items.append(b.choice("IT-FU-21", "选出正确的形式。", "Don't worry. I ___ help you.",
                      [("a", "will"), ("b", "am"), ("c", "was"), ("d", "do")],
                      ["a"], "临时承诺用 will。", 1, "will"))
items.append(b.translate("IT-FU-22", "翻译成英文。", "如果明天下雨，比赛就会推迟。",
                         ["If it rains tomorrow, the match will be put off."],
                         ["rains", "will"], ["will rain"],
                         "if 从句用现在时，主句用将来时。", 4, "main_present"))

items.append(b.choice("IT-FU-23", "选出正确的形式。", "He ___ back until next Friday.",
                      [("a", "won't be"), ("b", "isn't"), ("c", "wasn't"), ("d", "doesn't be")],
                      ["a"], "not…until 表“直到……才”，将来用 won't be。", 4, "negative"))
items.append(b.error_fix("IT-FU-24", "句中有一处结构重复，改正它。",
                         "I am going to will go there.", "am going to will go",
                         "am going to go", "be going to 与 will 不能叠用。", 4, "going_to"))
items.append(b.translate("IT-FU-25", "翻译成英文，用 be going to。", "我打算明天给他打电话。",
                         ["I am going to call him tomorrow."],
                         ["am going to"], ["will going"],
                         "已计划好 → be going to。", 3, "going_to"))
items.append(b.fill("IT-FU-26", "用括号里的词的正确形式填空。",
                    "Look! The baby {{b1}} off the bed!", "is going to fall", "(fall)",
                    "有明显迹象，用 be going to。", 4, "going_to"))
items.append(b.choice("IT-FU-27", "选出正确的形式。", "There ___ a meeting tomorrow afternoon.",
                      [("a", "will have"), ("b", "will be"), ("c", "is"), ("d", "were")],
                      ["b"], "there be 的将来时用 there will be。", 3, "there_be"))
items.append(b.error_fix("IT-FU-28", "句中有一处从句时态错误，改正它。",
                         "As soon as he will come, I will tell you.", "will come", "comes",
                         "as soon as 从句用一般现在时。", 4, "main_present"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.future_simple.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-FUTURE-SIMPLE", title="一般将来时",
        stage="junior", cefr="A2", grade="八年级上", category="tense",
        summary="will 与 be going to 的分工、否定与疑问、there will be、主将从现。",
        legacy_id="grammar-future-simple", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-FU",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-FUTURE-SIMPLE-LIVE",
        pack_title="一般将来时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：一般将来时", out=Path(args.out))
