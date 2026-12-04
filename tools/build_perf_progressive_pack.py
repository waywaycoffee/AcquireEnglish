"""现在完成进行时（G-PERF-PROGRESSIVE）题包：1 点 / 5 关 / 28 题。"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PERF-PROGRESSIVE"
b = Builder(POINT_ID, "error_kind:tense_perf_progressive")

CARDS = [
    {
        "title": "现在完成进行时 = have / has been doing：一直做到现在",
        "body_md": "结构：**have / has + been + 动词 -ing**。\n\n"
        "它表示**从过去开始、一直持续到现在（并且可能继续）**的动作：\n"
        "- I **have been learning** English for five years.\n"
        "- She **has been waiting** for two hours.\n"
        "- It **has been raining** since morning.\n\n"
        "**和现在完成时的分工**\n"
        "- 现在完成时强调**结果/数量**：I **have written** three letters.（写了三封）\n"
        "- 现在完成进行时强调**过程/持续**：I **have been writing** letters all morning.（一上午都在写）\n\n"
        "**for + 时间段**，**since + 时间点**：for two hours / since 2010 / since he left。",
        "examples": [
            {"en": "I have been learning English for five years.", "zh": "我学英语已经五年了。"},
            {"en": "She has been waiting for two hours.", "zh": "她已经等了两个小时。"},
            {"en": "It has been raining since morning.", "zh": "从早上起一直在下雨。"},
        ],
        "pitfall": "been 不能漏：~~I have learning English~~ 要写 have been learning。",
    },
    {
        "title": "哪些动词不能这么用",
        "body_md": "表示**状态、心理、拥有**的动词一般不用进行时，所以也不用完成进行时：\n\n"
        "- know、like、love、want、need、believe、understand、belong、have（拥有）\n"
        "- ✔ I **have known** him for ten years.\n"
        "- ✘ ~~I have been knowing him for ten years.~~\n\n"
        "**可以用的典型动词**：learn、wait、work、live、study、rain、read、write、prepare、look for。\n\n"
        "**注意 live / work / study 两种都行，意思略有差别**：\n"
        "- I **have lived** here for ten years.（住了十年，客观陈述）\n"
        "- I **have been living** here for ten years.（十年一直住这儿，强调持续）",
        "examples": [
            {"en": "I have known him for ten years.", "zh": "我认识他十年了。"},
            {"en": "He has been working here since 2020.", "zh": "他从 2020 年起一直在这里工作。"},
            {"en": "She has been looking for her keys all morning.", "zh": "她一上午都在找钥匙。"},
        ],
        "pitfall": "know / have（拥有）这类状态动词不能用完成进行时，要用现在完成时。",
    },
    {
        "title": "疑问、否定与常见时间标志",
        "body_md": "**疑问**：把 have / has 提前\n"
        "- **How long have** you **been studying** here?\n"
        "- **Has** it **been raining** long?\n\n"
        "**否定**：have / has 后面加 not\n"
        "- He **hasn't been feeling** well recently.\n\n"
        "**高频标志**：for + 时间段、since + 时间点、all morning / all day、"
        "How long…、these days、recently。\n\n"
        "**回答 How long 时两种时态都可以**，但强调“还在继续”时用完成进行时：\n"
        "- —How long have you been waiting? —For half an hour.",
        "examples": [
            {"en": "How long have you been studying here?", "zh": "你在这里学习多久了？"},
            {"en": "Has it been raining long?", "zh": "雨下很久了吗？"},
            {"en": "He hasn't been feeling well recently.", "zh": "他最近一直不太舒服。"},
        ],
        "pitfall": "How long 后面不能借 do：~~How long do you been waiting?~~",
    },
]

items = []
items.append(b.choice("IT-PCP-01", "选出正确的形式。",
                      "I ___ English for five years.",
                      [("a", "learn"), ("b", "have been learning"), ("c", "learned"), ("d", "am learning")],
                      ["b"], "for five years + 一直持续 → have been learning。", 3, "basic"))
items.append(b.fill("IT-PCP-02", "用括号里的词的正确形式填空。",
                    "She {{b1}} for two hours.", "has been waiting", "(wait)",
                    "she 用 has been + waiting。", 3, "basic"))
items.append(b.choice("IT-PCP-03", "选出正确的形式。", "It ___ since morning.",
                      [("a", "rains"), ("b", "has been raining"), ("c", "rained"), ("d", "is raining")],
                      ["b"], "since morning 提示持续到现在。", 3, "basic"))
items.append(b.choice("IT-PCP-04", "选出正确的形式。",
                      "They ___ in this city since 2010.",
                      [("a", "live"), ("b", "have been living"), ("c", "lived"), ("d", "are living")],
                      ["b"], "since 2010 + 持续 → have been living。", 3, "basic"))
items.append(b.fill("IT-PCP-05", "用括号里的词的正确形式填空。",
                    "He {{b1}} here since he graduated.", "has been working", "(work)",
                    "since + 从句，用完成进行时。", 4, "since"))
items.append(b.choice("IT-PCP-06", "选出正确的形式。", "How long ___ you been studying here?",
                      [("a", "have"), ("b", "has"), ("c", "do"), ("d", "are")],
                      ["a"], "you 对应 have，且已倒装。", 2, "question"))
items.append(b.fill("IT-PCP-07", "用括号里的词的正确形式填空。",
                    "My eyes are red because I {{b1}} all night.", "have been reading", "(read)",
                    "一晚上一直在读 → have been reading。", 4, "basic"))
items.append(b.choice("IT-PCP-08", "选出正确的形式。",
                      "She ___ for the bus for twenty minutes.",
                      [("a", "waited"), ("b", "has been waiting"), ("c", "waits"), ("d", "is waiting")],
                      ["b"], "for twenty minutes + 持续到现在。", 3, "basic"))

items.append(b.error_fix("IT-PCP-09", "句中有一处形式错误，改正它。",
                         "I have been learn English for five years.", "learn", "learning",
                         "have been 后面必须是 -ing。", 3, "basic"))
items.append(b.error_fix("IT-PCP-10", "句中有一处形式错误，改正它。",
                         "She has been wait for two hours.", "wait", "waiting",
                         "been 后面接 -ing。", 3, "basic"))
items.append(b.error_fix("IT-PCP-11", "句中有一处形式错误，改正它。",
                         "He has been worked here since 2020.", "worked", "working",
                         "完成进行时用 -ing，不用过去分词。", 3, "basic"))
items.append(b.error_fix("IT-PCP-12", "句中有一处形式错误，改正它。",
                         "They have been live here since 2010.", "live", "living",
                         "been 后面接 -ing。", 3, "basic"))
items.append(b.error_fix("IT-PCP-13", "句中有一处形式错误，改正它。",
                         "It has been rain since morning.", "rain", "raining",
                         "been 后面接 -ing。", 3, "basic"))

items.append(b.build("IT-PCP-14", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "have"), ("t3", "been"), ("t4", "learning"),
                      ("t5", "English"), ("t6", "for"), ("t7", "five"), ("t8", "years"),
                      ("t9", "learn")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8"],
                     "我学英语已经五年了。", "have been + learning。", 3, "basic"))
items.append(b.build("IT-PCP-15", "把词块排成一句通顺的英文。",
                     [("t1", "She"), ("t2", "has"), ("t3", "been"), ("t4", "waiting"),
                      ("t5", "for"), ("t6", "two"), ("t7", "hours"), ("t8", "waited")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
                     "她已经等了两小时。", "has been waiting。", 3, "basic"))
items.append(b.build("IT-PCP-16", "把词块排成一句通顺的英文。",
                     [("t1", "He"), ("t2", "has"), ("t3", "been"), ("t4", "reading"),
                      ("t5", "since"), ("t6", "morning"), ("t7", "read")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "他从早上起就在看书。", "since + 时间点。", 3, "since"))

items.append(b.transform("IT-PCP-17", "用现在完成进行时改写。",
                         "He started to work here in 2020.", "用 since 2020 改写",
                         ["He has been working here since 2020."],
                         "started → has been working。", 4, "transform"))
items.append(b.transform("IT-PCP-18", "用现在完成进行时改写原因。",
                         "She is tired because she has cleaned the house.", "改成完成进行时",
                         ["She is tired because she has been cleaning the house."],
                         "强调一上午一直在打扫 → has been cleaning。", 5, "transform"))
items.append(b.fill("IT-PCP-19", "填入正确的词。",
                    "How long {{b1}} you been waiting?", "have", "疑问句",
                    "you 对应 have。", 2, "question"))
items.append(b.choice("IT-PCP-20", "选出正确的形式。",
                      "My hands are dirty because I ___ the car.",
                      [("a", "washed"), ("b", "have been washing"), ("c", "wash"), ("d", "am washing")],
                      ["b"], "手上还脏，说明一直在洗 → have been washing。", 4, "basic"))
items.append(b.choice("IT-PCP-21", "选出正确的形式。",
                      "He ___ three letters since morning.",
                      [("a", "has been writing"), ("b", "has written"), ("c", "wrote"), ("d", "writes")],
                      ["b"], "强调数量结果用现在完成时。", 5, "result_vs_process"))
items.append(b.translate("IT-PCP-22", "翻译成英文。", "他们从 2015 年起就住在这里。",
                         ["They have been living here since 2015."],
                         ["have been living", "since"], ["lived since"],
                         "since + 时间点，用完成进行时。", 4, "translate"))

items.append(b.choice("IT-PCP-23", "选出正确的形式。",
                      "She ___ for three hours, but she hasn't finished the report.",
                      [("a", "has written"), ("b", "has been writing"), ("c", "wrote"), ("d", "writes")],
                      ["b"], "还没写完，强调过程 → has been writing。", 5, "result_vs_process"))
items.append(b.error_fix("IT-PCP-24", "句中有一处时态错误，改正它。",
                         "I have been knowing him for ten years.", "have been knowing", "have known",
                         "know 是状态动词，不用完成进行时。", 5, "state_verb"))
items.append(b.translate("IT-PCP-25", "翻译成英文。", "自从上周以来，他一直在准备考试。",
                         ["He has been preparing for the exam since last week."],
                         ["has been preparing", "since"], ["prepared since"],
                         "since last week + 持续 → has been preparing。", 5, "translate"))
items.append(b.fill("IT-PCP-26", "用括号里的词的正确形式填空。",
                    "It {{b1}} since last night.", "has been snowing", "(snow)",
                    "it 用 has been + snowing。", 3, "basic"))
items.append(b.choice("IT-PCP-27", "选出正确的形式。", "How many books ___ you read this month?",
                      [("a", "have"), ("b", "has"), ("c", "did"), ("d", "are")],
                      ["a"], "问数量用现在完成时，you 对应 have。", 4, "result_vs_process"))
items.append(b.error_fix("IT-PCP-28", "句中有一处形式错误，改正它。",
                         "He has been work here for two years.", "work", "working",
                         "been 后面接 -ing。", 3, "basic"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.perf_progressive.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PERF-PROGRESSIVE", title="现在完成进行时",
        stage="senior", cefr="B1", grade="高二", category="tense",
        summary="have/has been doing、for 与 since、状态动词限制、过程与结果的分工。",
        legacy_id="grammar-perf-progressive", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PCP",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PERF-PROGRESSIVE-LIVE",
        pack_title="现在完成进行时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：现在完成进行时", out=Path(args.out))
