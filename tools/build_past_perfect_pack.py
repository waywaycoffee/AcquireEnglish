"""过去完成时（G-PAST-PERFECT）题包：1 点 / 5 关 / 28 题。"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PAST-PERFECT"
b = Builder(POINT_ID, "error_kind:tense_past_perfect")

CARDS = [
    {
        "title": "过去完成时 = had + 过去分词：过去的过去",
        "body_md": "结构：**had + 过去分词**（所有人称都用 had）。\n\n"
        "它表示**在过去某个时间点之前已经完成的动作**，即“过去的过去”：\n"
        "- **When I got to the station**, the train **had left**.（火车先走，我到后到）\n"
        "- **By the time we arrived**, the film **had begun**.\n"
        "- He told me that he **had read** the book before.\n\n"
        "**判断口诀**：句子里先有一个过去动作作参照点，更早的那个用 had done。\n\n"
        "**常见时间标志**：by the time、before、after、already、yet、never、"
        "It was the first time that…",
        "examples": [
            {"en": "When I got to the station, the train had left.", "zh": "我到车站时火车已经开走了。"},
            {"en": "By the time we arrived, the film had begun.", "zh": "我们到时电影已经开始了。"},
            {"en": "She said she had seen the film before.", "zh": "她说她以前看过这部电影。"},
        ],
        "pitfall": "只有一个过去动作时不要用 had done；had done 必须有另一个过去时间作参照。",
    },
    {
        "title": "by the time / before / after 的固定搭配",
        "body_md": "**by the time + 过去时，主句用 had done**：\n"
        "- **By the time** he **came**, we **had finished** the work.\n\n"
        "**before / after 两边都可以是过去时，但更早的那个常写成 had done**：\n"
        "- **After** he **had eaten** dinner, he went out.\n"
        "- He **had finished** his homework **before** dinner.\n\n"
        "**注意：after / before 引导从句时，主句也可以用一般过去时**，因为连词已经表明先后：\n"
        "- After he finished dinner, he went out.（也对）\n"
        "- 但 **by the time** 后面几乎总配 had done。\n\n"
        "**It was the first time that + had done**：\n"
        "- It was the first time that I **had been** there.",
        "examples": [
            {"en": "By the time he came, we had finished the work.", "zh": "他来到时我们已经完成工作了。"},
            {"en": "After he had eaten dinner, he went out.", "zh": "吃完晚饭后他出去了。"},
            {"en": "It was the first time that I had been there.", "zh": "那是我第一次去那里。"},
        ],
        "pitfall": "by the time 后面别用将来时；主句也不是 will have done（那是将来完成时）。",
    },
    {
        "title": "和现在完成时的分工，以及两个高频错",
        "body_md": "**现在完成时 vs 过去完成时**\n"
        "- 现在完成时：以**现在**为参照——I **have finished** the work.（现在完成了）\n"
        "- 过去完成时：以**过去**为参照——I **had finished** the work before he came.\n\n"
        "**过去分词不要写错**\n"
        "- go → went → **gone**（不是 ~~had went~~）\n"
        "- begin → began → **begun**\n"
        "- eat → ate → **eaten**\n"
        "- see → saw → **seen**\n"
        "- write → wrote → **written**\n\n"
        "**两个高频错**\n"
        "1. 用过去式代替过去分词：~~had went~~ / ~~had began~~\n"
        "2. 该用 had 的地方用了一般过去时：~~When I arrived, he already left.~~ → had already left",
        "examples": [
            {"en": "I have finished the work.", "zh": "我（现在）已完成工作。"},
            {"en": "I had finished the work before he came.", "zh": "他来之前我就完成了工作。"},
            {"en": "He had gone home before I called.", "zh": "我打电话前他已经回家了。"},
        ],
        "pitfall": "had 后面必须跟过去分词，不能跟过去式：had went / had began 都是错的。",
    },
]

items = []
items.append(b.choice("IT-PD-01", "选出正确的形式。",
                      "When I got to the station, the train ___.",
                      [("a", "left"), ("b", "had left"), ("c", "has left"), ("d", "leaves")],
                      ["b"], "火车先走，用过去完成时。", 3, "basic"))
items.append(b.fill("IT-PD-02", "用括号里的词的正确形式填空。",
                    "He {{b1}} his homework before dinner.", "had finished", "(finish)",
                    "晚饭前已完成 → had finished。", 3, "basic"))
items.append(b.choice("IT-PD-03", "选出正确的形式。",
                      "By the time we arrived, the film ___.",
                      [("a", "began"), ("b", "had begun"), ("c", "begins"), ("d", "has begun")],
                      ["b"], "by the time + 过去时，主句用 had done。", 3, "by_the_time"))
items.append(b.choice("IT-PD-04", "选出正确的形式。",
                      "She told me that she ___ the book before.",
                      [("a", "read"), ("b", "had read"), ("c", "reads"), ("d", "has read")],
                      ["b"], "主句是过去时，更早的动作要用 had done。", 3, "reported"))
items.append(b.fill("IT-PD-05", "用括号里的词的正确形式填空。",
                    "After he {{b1}} dinner, he went out.", "had eaten", "(eat)",
                    "eat 的过去分词是 eaten。", 4, "participle"))
items.append(b.choice("IT-PD-06", "选出正确的形式。",
                      "I ___ him before we met at the party.",
                      [("a", "never saw"), ("b", "had never seen"),
                       ("c", "never see"), ("d", "have never seen")],
                      ["b"], "见面之前从未见过 → had never seen。", 4, "basic"))
items.append(b.fill("IT-PD-07", "用括号里的词的正确形式填空。",
                    "They {{b1}} when we arrived.", "hadn't left", "(not leave)",
                    "否定：had not + 过去分词。", 3, "negative"))
items.append(b.choice("IT-PD-08", "选出正确的形式。",
                      "It was the first time that I ___ there.",
                      [("a", "have been"), ("b", "had been"), ("c", "was"), ("d", "am")],
                      ["b"], "It was the first time that + had done。", 4, "first_time"))

items.append(b.error_fix("IT-PD-09", "句中有一处时态错误，改正它。",
                         "When I arrived, he already left.", "already left", "had already left",
                         "两个过去动作，更早的用 had done。", 4, "basic"))
items.append(b.error_fix("IT-PD-10", "句中有一处分词错误，改正它。",
                         "She had went home before I called.", "went", "gone",
                         "go 的过去分词是 gone。", 3, "participle"))
items.append(b.error_fix("IT-PD-11", "句中有一处时态错误，改正它。",
                         "By the time he came, we finished the work.", "finished", "had finished",
                         "by the time 主句用过去完成时。", 4, "by_the_time"))
items.append(b.error_fix("IT-PD-12", "句中有一处时态错误，改正它。",
                         "He told me he has seen the film.", "has seen", "had seen",
                         "主句过去时，从句用过去完成时。", 4, "reported"))
items.append(b.error_fix("IT-PD-13", "句中有一处分词错误，改正它。",
                         "After he had ate dinner, he went out.", "ate", "eaten",
                         "eat 的过去分词是 eaten。", 3, "participle"))

items.append(b.build("IT-PD-14", "把词块排成一句通顺的英文。",
                     [("t1", "When"), ("t2", "I"), ("t3", "got"), ("t4", "to"),
                      ("t5", "the"), ("t6", "station"), ("t7", "the"), ("t8", "train"),
                      ("t9", "had"), ("t10", "already"), ("t11", "left"), ("t12", "has")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10", "t11"],
                     "我到车站时火车已经开走了。", "参照点是 got，更早的动作 had left。", 4, "basic"))
items.append(b.build("IT-PD-15", "把词块排成一句通顺的英文。",
                     [("t1", "He"), ("t2", "went"), ("t3", "to"), ("t4", "bed"),
                      ("t5", "after"), ("t6", "he"), ("t7", "had"), ("t8", "finished"),
                      ("t9", "his"), ("t10", "homework"), ("t11", "finish")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10"],
                     "他做完作业才去睡觉。", "after 从句用 had finished。", 4, "basic"))
items.append(b.build("IT-PD-16", "把词块排成一句通顺的英文。",
                     [("t1", "She"), ("t2", "said"), ("t3", "she"), ("t4", "had"),
                      ("t5", "read"), ("t6", "the"), ("t7", "book"), ("t8", "before"),
                      ("t9", "reads")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
                     "她说她以前读过这本书。", "宾语从句用过去完成时。", 4, "reported"))

items.append(b.transform("IT-PD-17", "把两个句子合并成一句（用 when）。",
                         "He left. Then I arrived.", "用 when 合并，突出先后",
                         ["When I arrived, he had already left."],
                         "我到达时他已离开 → had already left。", 5, "transform"))
items.append(b.transform("IT-PD-18", "把句子改成过去完成时（加 before noon）。",
                         "She has finished the work.", "改成过去完成时",
                         ["She had finished the work before noon."],
                         "以过去时间为参照，用 had finished。", 4, "transform"))
items.append(b.fill("IT-PD-19", "用括号里第一个词的正确形式填空。",
                    "By the time the police {{b1}}, the thief had run away.", "arrived", "(arrive)",
                    "by the time 从句用一般过去时。", 4, "by_the_time"))
items.append(b.choice("IT-PD-20", "选出正确的形式。",
                      "I realized I ___ my keys at home.",
                      [("a", "left"), ("b", "had left"), ("c", "have left"), ("d", "leave")],
                      ["b"], "意识到之前已经忘带 → had left。", 4, "basic"))
items.append(b.choice("IT-PD-21", "选出正确的形式。",
                      "It was the first time he ___ a plane.",
                      [("a", "has taken"), ("b", "had taken"), ("c", "took"), ("d", "takes")],
                      ["b"], "It was the first time that + had done。", 4, "first_time"))
items.append(b.translate("IT-PD-22", "翻译成英文。", "等我到那儿时，他们已经走了。",
                         ["When I got there, they had already left."],
                         ["had already left"], ["already left"],
                         "过去参照点 + 更早动作 → had left。", 4, "translate"))

items.append(b.choice("IT-PD-23", "选出正确的形式。",
                      "By last year, he ___ in the factory for ten years.",
                      [("a", "worked"), ("b", "had worked"), ("c", "has worked"), ("d", "works")],
                      ["b"], "by last year 是过去参照点，用过去完成时。", 5, "by_the_time"))
items.append(b.error_fix("IT-PD-24", "句中有一处分词错误，改正它。",
                         "When we got to the cinema, the film had began.", "began", "begun",
                         "begin 的过去分词是 begun。", 4, "participle"))
items.append(b.translate("IT-PD-25", "翻译成英文。", "他告诉我他已经完成了工作。",
                         ["He told me that he had finished the work."],
                         ["had finished"], ["has finished"],
                         "宾语从句随主句用过去完成时。", 4, "reported"))
items.append(b.fill("IT-PD-26", "用括号里的词的正确形式填空。",
                    "She {{b1}} the film before we talked about it.", "hadn't seen", "(not see)",
                    "否定：hadn't + seen。", 4, "negative"))
items.append(b.choice("IT-PD-27", "选出正确的形式。",
                      "After she ___ the letter, she went out.",
                      [("a", "wrote"), ("b", "had written"), ("c", "writes"), ("d", "is writing")],
                      ["b"], "先写后出门，用过去完成时。", 4, "basic"))
items.append(b.error_fix("IT-PD-28", "句中有一处分词错误，改正它。",
                         "He had went to school before I got up.", "went", "gone",
                         "go 的过去分词是 gone。", 3, "participle"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.past_perfect.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PAST-PERFECT", title="过去完成时",
        stage="senior", cefr="B1", grade="高一", category="tense",
        summary="had + 过去分词、by the time 与 before/after、与现在完成时的分工、过去分词错误。",
        legacy_id="grammar-past-perfect", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PD",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PAST-PERFECT-LIVE",
        pack_title="过去完成时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：过去完成时", out=Path(args.out))
