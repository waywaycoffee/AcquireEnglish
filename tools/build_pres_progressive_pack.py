"""现在进行时（G-PRES-PROGRESSIVE）题包：1 点 / 5 关 / 28 题。"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PRES-PROGRESSIVE"
b = Builder(POINT_ID, "error_kind:tense_pres_progressive")

CARDS = [
    {
        "title": "现在进行时 = be + doing：正在发生的事",
        "body_md": "结构：**am / is / are + 动词 -ing**。它只讲三件事：\n\n"
        "1. **说话这一刻正在做**：Look! He **is running**.\n"
        "2. **现阶段一直在做**（不一定此刻）：I **am reading** a novel these days.\n"
        "3. **即将发生的安排**（多与 go / come / leave 连用）：We **are leaving** tomorrow.\n\n"
        "**标志词**：now、right now、at the moment、Look!、Listen!、these days。\n\n"
        "**注意**：be 动词随主语变，动词本身永远 -ing，不能再加 -s：\n"
        "- ✔ He **is playing** football.\n"
        "- ✘ ~~He is plays football.~~ / ~~He playing football.~~",
        "examples": [
            {"en": "Look! The boys are playing football.", "zh": "看！男孩们正在踢足球。"},
            {"en": "She is reading a book now.", "zh": "她现在正在读书。"},
            {"en": "We are leaving tomorrow.", "zh": "我们明天出发。"},
        ],
        "pitfall": "最常见的错是漏掉 be，或把动词又加 -s：is play / is plays 都不对。",
    },
    {
        "title": "-ing 的拼写规则",
        "body_md": "四种情况，覆盖初高中全部考点：\n\n"
        "1. **一般直接加 -ing**：play → playing、read → reading、study → studying\n"
        "2. **以不发音 e 结尾，去 e 加 -ing**：make → making、write → writing、take → taking\n"
        "3. **重读闭音节，双写末尾字母**：run → running、swim → swimming、sit → sitting、"
        "begin → beginning、get → getting\n"
        "4. **ie 结尾变 y**：lie → lying、die → dying、tie → tying\n\n"
        "**易错清单**\n"
        "- writeing ✘ → writing ✔\n"
        "- runing ✘ → running ✔\n"
        "- lieing ✘ → lying ✔\n"
        "- see → seeing（不是 seiing）",
        "examples": [
            {"en": "He is writing a letter.", "zh": "他正在写信。"},
            {"en": "They are swimming in the pool.", "zh": "他们正在池子里游泳。"},
            {"en": "The dog is lying on the floor.", "zh": "狗躺在地板上。"},
        ],
        "pitfall": "双写只发生在“重读闭音节”，visit → visiting 不双写。",
    },
    {
        "title": "否定、疑问，以及和一般现在时的分工",
        "body_md": "**否定**：be 后面加 not\n"
        "- She **is not (isn't)** sleeping.\n"
        "- They **are not (aren't)** playing.\n\n"
        "**疑问**：be 提到句首\n"
        "- **Is** he working now? — Yes, he is. / No, he isn't.\n"
        "- **What are** you doing?\n\n"
        "**一般现在时 vs 现在进行时**\n"
        "- 一般现在时讲**习惯、事实**：He **plays** football every day.\n"
        "- 现在进行时讲**此刻正在**：He **is playing** football now.\n\n"
        "**这几个动词一般不用进行时**（表示状态而非动作）：like、know、want、need、believe、have（拥有）。\n"
        "- ✔ I **know** the answer. / ✘ ~~I am knowing the answer.~~",
        "examples": [
            {"en": "She isn't sleeping.", "zh": "她没在睡觉。"},
            {"en": "What are you doing?", "zh": "你在做什么？"},
            {"en": "He plays football every day, but now he is playing basketball.", "zh": "他每天踢足球，但现在在打篮球。"},
        ],
        "pitfall": "疑问句别再借 do：~~Do you are listening?~~ 要写 Are you listening?",
    },
]

items = []
items.append(b.choice("IT-PRG-01", "选出正确的形式。", "Look! The boys ___ football.",
                      [("a", "play"), ("b", "are playing"), ("c", "played"), ("d", "is playing")],
                      ["b"], "Look! 提示此刻正在，复数主语用 are playing。", 1, "basic"))
items.append(b.fill("IT-PRG-02", "用括号里的词的正确形式填空。",
                    "She {{b1}} a book now.", "is reading", "(read) she",
                    "she + is + reading。", 1, "basic"))
items.append(b.choice("IT-PRG-03", "选出正确的形式。", "Listen! Someone ___ at the door.",
                      [("a", "knocks"), ("b", "is knocking"), ("c", "knocked"), ("d", "are knocking")],
                      ["b"], "Listen! 提示此刻正在，someone 作单数。", 1, "basic"))
items.append(b.fill("IT-PRG-04", "用括号里的词的正确形式填空（注意拼写）。",
                    "They {{b1}} in the pool at the moment.", "are swimming", "(swim)",
                    "swim 重读闭音节，双写 m。", 2, "spelling"))
items.append(b.choice("IT-PRG-05", "选出正确的形式。", "He ___ TV every evening.",
                      [("a", "watches"), ("b", "is watching"), ("c", "watched"), ("d", "watch")],
                      ["a"], "every evening 是习惯，用一般现在时。", 2, "contrast"))
items.append(b.choice("IT-PRG-06", "选出正确的形式。", "It ___ outside now.",
                      [("a", "rains"), ("b", "is raining"), ("c", "rained"), ("d", "rain")],
                      ["b"], "now 提示正在进行。", 1, "basic"))
items.append(b.fill("IT-PRG-07", "用括号里的词的正确形式填空。",
                    "I {{b1}} a letter to my friend now.", "am writing", "(write)",
                    "write 去 e 加 -ing。", 2, "spelling"))
items.append(b.choice("IT-PRG-08", "选出正确的形式。", "___ you listening to me?",
                      [("a", "Do"), ("b", "Are"), ("c", "Is"), ("d", "Does")],
                      ["b"], "现在进行时的疑问句把 are 提前。", 2, "question"))

items.append(b.error_fix("IT-PRG-09", "句中有一处形式错误，改正它。",
                         "She is run in the park.", "run", "running",
                         "be 后面必须是 -ing，且 run 要双写。", 2, "spelling"))
items.append(b.error_fix("IT-PRG-10", "句中有一处形式错误，改正它。",
                         "They are play basketball.", "play", "playing",
                         "are 后面接 -ing 形式。", 2, "basic"))
items.append(b.error_fix("IT-PRG-11", "句中有一处形式错误，改正它。",
                         "He is lie on the bed.", "lie", "lying",
                         "lie → lying（ie 变 y）。", 3, "spelling"))
items.append(b.error_fix("IT-PRG-12", "句中有一处形式错误，改正它。",
                         "Look! The bus come.", "come", "is coming",
                         "Look! 提示正在进行，且要补 be 动词。", 2, "basic"))
items.append(b.error_fix("IT-PRG-13", "句中有一处形式错误，改正它。",
                         "She is make a cake now.", "make", "making",
                         "make 去 e 加 -ing。", 2, "spelling"))

items.append(b.build("IT-PRG-14", "把词块排成一句通顺的英文。",
                     [("t1", "They"), ("t2", "are"), ("t3", "reading"),
                      ("t4", "in"), ("t5", "the"), ("t6", "classroom"),
                      ("t7", "read")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "他们正在教室里读书。", "are + reading，read 是干扰项。", 2, "basic"))
items.append(b.build("IT-PRG-15", "把词块排成一句通顺的英文。",
                     [("t1", "Look"), ("t2", "the"), ("t3", "boy"), ("t4", "is"),
                      ("t5", "running"), ("t6", "runs")],
                     ["t1", "t2", "t3", "t4", "t5"],
                     "看！那个男孩在跑。", "Look! 后用现在进行时。", 2, "basic"))
items.append(b.build("IT-PRG-16", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "am"), ("t3", "doing"), ("t4", "my"),
                      ("t5", "homework"), ("t6", "now"), ("t7", "do")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "现在我正在写作业。", "am + doing。", 2, "basic"))

items.append(b.transform("IT-PRG-17", "把句子改成现在进行时（时间状语改为 now）。",
                         "He plays football every day.", "改成现在进行时",
                         ["He is playing football now."],
                         "习惯 → 此刻：is playing。", 3, "transform"))
items.append(b.transform("IT-PRG-18", "把句子改成否定句。",
                         "They are watching TV.", "改成否定句",
                         ["They are not watching TV.", "They aren't watching TV."],
                         "be 后面加 not。", 2, "negative"))
items.append(b.fill("IT-PRG-19", "填入正确的词。",
                    "What {{b1}} you doing now?", "are", "疑问句",
                    "you 对应 are。", 2, "question"))
items.append(b.choice("IT-PRG-20", "选出正确的形式。",
                      "The girl ___ in the room. Don't disturb her.",
                      [("a", "studies"), ("b", "is studying"), ("c", "studied"), ("d", "study")],
                      ["b"], "她此刻正在学习，用现在进行时。", 3, "basic"))
items.append(b.choice("IT-PRG-21", "选出正确的形式。", "Listen! The birds ___ in the tree.",
                      [("a", "sing"), ("b", "are singing"), ("c", "sang"), ("d", "is singing")],
                      ["b"], "Listen! 提示正在进行，复数用 are。", 2, "basic"))
items.append(b.translate("IT-PRG-22", "翻译成英文。", "他正在打电话。",
                         ["He is making a phone call.", "He is talking on the phone."],
                         ["is"], ["call"],
                         "现在进行时：is making / is talking。", 3, "translate"))

items.append(b.choice("IT-PRG-23", "选出正确的形式。",
                      "Look! The children ___ in the garden.",
                      [("a", "play"), ("b", "are playing"), ("c", "plays"), ("d", "played")],
                      ["b"], "Look! + 复数主语 → are playing。", 2, "basic"))
items.append(b.error_fix("IT-PRG-24", "句中有一处拼写错误，改正它。",
                         "She is writeing a letter.", "writeing", "writing",
                         "write 去 e 加 -ing。", 3, "spelling"))
items.append(b.translate("IT-PRG-25", "翻译成英文。", "我们正在等公交车。",
                         ["We are waiting for the bus."],
                         ["are waiting"], ["wait"],
                         "wait for the bus，用现在进行时。", 3, "translate"))
items.append(b.fill("IT-PRG-26", "用括号里的词的正确形式填空。",
                    "Be quiet! The baby {{b1}}.", "is sleeping", "(sleep)",
                    "the baby 是单数，用 is sleeping。", 2, "basic"))
items.append(b.choice("IT-PRG-27", "选出正确的形式。", "___ he working now?",
                      [("a", "Is"), ("b", "Does"), ("c", "Are"), ("d", "Do")],
                      ["a"], "现在进行时疑问句：Is + he + doing。", 2, "question"))
items.append(b.error_fix("IT-PRG-28", "句中有一处主谓一致错误，改正它。",
                         "The students is listening to the teacher.", "is", "are",
                         "students 是复数，用 are。", 3, "agreement"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.pres_progressive.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PRES-PROGRESSIVE", title="现在进行时",
        stage="junior", cefr="A1", grade="七年级上", category="tense",
        summary="be + doing 的构成与用法、-ing 拼写规则、否定疑问、与一般现在时的分工。",
        legacy_id="grammar-pres-progressive", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PRG",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PRES-PROGRESSIVE-LIVE",
        pack_title="现在进行时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：现在进行时", out=Path(args.out))
