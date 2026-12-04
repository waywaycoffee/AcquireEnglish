"""现在完成时（G-PRES-PERFECT）题包：1 点 / 5 关 / 28 题。

原来的骨架版只有 4 关 8 题，这里按统一标准补齐。
"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PRES-PERFECT"
b = Builder(POINT_ID, "error_kind:tense_pres_perfect")

CARDS = [
    {
        "title": "现在完成时 = have / has + 过去分词：过去发生，影响现在",
        "body_md": "**结构**：I / you / we / they **have** + 过去分词；he / she / it **has** + 过去分词。\n\n"
        "**两个核心用法**\n"
        "1. **到现在为止已完成，结果还在影响现在**：I **have lost** my keys.（现在进不去门）\n"
        "2. **从过去持续到现在**：He **has lived** here for ten years.（现在还住这儿）\n\n"
        "**过去分词**：规则动词 -ed（worked、played）；不规则要背——"
        "go → gone，see → seen，eat → eaten，write → written，do → done，be → been，"
        "take → taken，buy → bought。",
        "examples": [
            {"en": "I have lost my keys.", "zh": "我把钥匙丢了（现在还没找到）。"},
            {"en": "She has lived here for ten years.", "zh": "她在这里住了十年。"},
            {"en": "We have finished the work.", "zh": "我们已经完成工作了。"},
        ],
        "pitfall": "has / have 后面必须是过去分词：~~I have went~~ 应为 have gone。",
    },
    {
        "title": "for 与 since、already / yet / ever / never",
        "body_md": "**for + 一段时间**，**since + 时间点**\n"
        "- for three years / for a long time\n"
        "- since 2015 / since last week / since he left\n\n"
        "**already**（肯定句，已经）、**yet**（否定/疑问，还/已经）\n"
        "- I **have already** finished it.\n"
        "- I **haven't** finished it **yet**.\n"
        "- **Have** you finished it **yet**?\n\n"
        "**ever**（曾经，多用于疑问）、**never**（从未）\n"
        "- **Have** you **ever been** to Beijing?\n"
        "- I **have never seen** such a big fish.",
        "examples": [
            {"en": "I have known him for five years.", "zh": "我认识他五年了。"},
            {"en": "She has been ill since Monday.", "zh": "她从周一起就病了。"},
            {"en": "Have you ever been to Beijing?", "zh": "你去过北京吗？"},
        ],
        "pitfall": "since 后面跟时间点，不能跟“一段时间”：~~since three years~~ 应为 for three years。",
    },
    {
        "title": "和一般过去时的分工：有没有明确的过去时间",
        "body_md": "**判断关键：句子里有没有明确的过去时间点**\n"
        "- 有 yesterday / last week / in 2010 / two days ago / just now → **一般过去时**\n"
        "  - I **saw** him yesterday.（✘ have seen him yesterday）\n"
        "- 没有明确过去时间，强调“对现在的影响” → **现在完成时**\n"
        "  - I **have seen** the film.（知道内容了）\n\n"
        "**中文“了”不等于完成时**，要看时间状语。\n\n"
        "**现在完成时不能和明确过去时间连用**，这是最高频的错误。\n\n"
        "**have gone to vs have been to**\n"
        "- He **has gone to** Shanghai.（去了，人还在那儿）\n"
        "- He **has been to** Shanghai.（去过，人已回来）",
        "examples": [
            {"en": "I saw him yesterday.", "zh": "我昨天见到他了。"},
            {"en": "I have seen the film.", "zh": "我看过这部电影。"},
            {"en": "He has gone to Shanghai.", "zh": "他去上海了（还没回来）。"},
        ],
        "pitfall": "现在完成时 + yesterday / last week / ago 一律是错的。",
    },
]

items = []
items.append(b.choice("IT-PC-01", "选出正确的形式。", "I ___ my homework already.",
                      [("a", "finish"), ("b", "have finished"), ("c", "finished"), ("d", "am finishing")],
                      ["b"], "already + 现在完成时。", 2, "basic"))
items.append(b.choice("IT-PC-02", "选出正确的形式。", "She ___ here for ten years.",
                      [("a", "lives"), ("b", "has lived"), ("c", "lived"), ("d", "is living")],
                      ["b"], "for ten years 持续到现在。", 2, "for_since"))
items.append(b.fill("IT-PC-03", "用括号里的词的正确形式填空。",
                    "He {{b1}} to Beijing twice.", "has been", "(be)",
                    "have/has + 过去分词，he 用 has been。", 2, "irregular"))
items.append(b.choice("IT-PC-04", "选出正确的形式。", "They ___ the film yet.",
                      [("a", "didn't see"), ("b", "haven't seen"), ("c", "don't see"), ("d", "aren't seeing")],
                      ["b"], "yet 用于否定完成时。", 3, "yet"))
items.append(b.choice("IT-PC-05", "选出正确的形式。", "___ you ever been to Shanghai?",
                      [("a", "Did"), ("b", "Have"), ("c", "Are"), ("d", "Do")],
                      ["b"], "ever 用于现在完成时疑问。", 2, "question"))
items.append(b.fill("IT-PC-06", "用括号里的词的正确形式填空。",
                    "I {{b1}} him for five years.", "have known", "(know)",
                    "know 是状态动词，用现在完成时。", 3, "state_verb"))
items.append(b.choice("IT-PC-07", "选出正确的形式。", "He ___ a new bike.",
                      [("a", "has bought"), ("b", "have bought"), ("c", "boughts"), ("d", "is buy")],
                      ["a"], "he 用 has + bought。", 2, "irregular"))
items.append(b.fill("IT-PC-08", "用括号里的词的正确形式填空。",
                    "We {{b1}} in this city since 2018.", "have lived", "(live)",
                    "since 2018 + 持续，用现在完成时。", 3, "for_since"))

items.append(b.error_fix("IT-PC-09", "句中有一处形式错误，改正它。",
                         "I have went to the park.", "went", "gone", "go 的过去分词是 gone。", 2, "irregular"))
items.append(b.error_fix("IT-PC-10", "句中有一处形式错误，改正它。",
                         "She has live here for ten years.", "live", "lived", "has 后面用过去分词。", 2, "basic"))
items.append(b.error_fix("IT-PC-11", "句中有一处形式错误，改正它。",
                         "I have seen him yesterday.", "have seen", "saw", "yesterday 用一般过去时。", 3, "vs_past"))
items.append(b.error_fix("IT-PC-12", "句中有一处形式错误，改正它。",
                         "He has been ill since three days.", "since three days", "for three days",
                         "一段时间用 for。", 3, "for_since"))
items.append(b.error_fix("IT-PC-13", "句中有一处形式错误，改正它。",
                         "They hasn't finished the work.", "hasn't", "haven't", "they 用 haven't。", 2, "negative"))

items.append(b.build("IT-PC-14", "把词块排成一句通顺的英文。",
                     [("t1", "I"), ("t2", "have"), ("t3", "finished"), ("t4", "my"),
                      ("t5", "homework"), ("t6", "finish")],
                     ["t1", "t2", "t3", "t4", "t5"],
                     "我已经完成作业了。", "have + 过去分词。", 2, "basic"))
items.append(b.build("IT-PC-15", "把词块排成一句通顺的英文。",
                     [("t1", "She"), ("t2", "has"), ("t3", "lived"), ("t4", "here"),
                      ("t5", "for"), ("t6", "ten"), ("t7", "years"), ("t8", "live")],
                     ["t1", "t2", "t3", "t4", "t5", "t6", "t7"],
                     "她在这里住了十年。", "for + 一段时间。", 2, "for_since"))
items.append(b.build("IT-PC-16", "把词块排成一句通顺的英文。",
                     [("t1", "Have"), ("t2", "you"), ("t3", "ever"), ("t4", "been"),
                      ("t5", "to"), ("t6", "Beijing"), ("t7", "be")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "你去过北京吗？", "ever 用于完成时疑问。", 3, "question"))

items.append(b.transform("IT-PC-17", "把句子改成现在完成时。",
                         "He went to Shanghai.", "改成现在完成时（人还没回来）",
                         ["He has gone to Shanghai."],
                         "have gone to 表示人还在那边。", 4, "gone_been"))
items.append(b.transform("IT-PC-18", "改成否定句。",
                         "She has finished her homework.", "改成否定",
                         ["She hasn't finished her homework."],
                         "has 后面加 not。", 3, "negative"))
items.append(b.transform("IT-PC-19", "改成一般疑问句。",
                         "They have seen the film.", "改成一般疑问句",
                         ["Have they seen the film?"],
                         "Have 提到句首。", 3, "question"))
items.append(b.fill("IT-PC-20", "填入正确的词。",
                    "How long {{b1}} you been in China?", "have", "特殊疑问",
                    "you 用 have。", 2, "question"))
items.append(b.choice("IT-PC-21", "选出正确的形式。",
                      "I ___ this book three times.",
                      [("a", "read"), ("b", "have read"), ("c", "am reading"), ("d", "reads")],
                      ["b"], "三次到现在为止，用现在完成时。", 3, "basic"))
items.append(b.translate("IT-PC-22", "翻译成英文。", "我们已经学过 1000 个单词了。",
                         ["We have learned 1000 words."],
                         ["have learned"], ["have learn"],
                         "have + learned。", 3, "translate"))

items.append(b.choice("IT-PC-23", "选出正确的形式。",
                      "My father ___ to Guangzhou twice.",
                      [("a", "has gone"), ("b", "has been"), ("c", "went"), ("d", "goes")],
                      ["b"], "去过两次，人已回来，用 has been。", 4, "gone_been"))
items.append(b.error_fix("IT-PC-24", "句中有一处形式错误，改正它。",
                         "I have bought a bike last week.", "have bought", "bought",
                         "last week 用一般过去时。", 3, "vs_past"))
items.append(b.translate("IT-PC-25", "翻译成英文。", "他还没写完作业。",
                         ["He hasn't finished his homework yet."],
                         ["hasn't", "yet"], ["didn't finish yet"],
                         "否定完成时 + yet。", 4, "translate"))
items.append(b.fill("IT-PC-26", "用括号里的词的正确形式填空。",
                    "She {{b1}} never been to the sea.", "has", "(have)",
                    "she 用 has。", 2, "basic"))
items.append(b.choice("IT-PC-27", "选出正确的形式。",
                      "It is the first time that I ___ here.",
                      [("a", "come"), ("b", "have come"), ("c", "came"), ("d", "am coming")],
                      ["b"], "It is the first time that + 现在完成时。", 4, "first_time"))
items.append(b.transform("IT-PC-28", "改成现在完成时，保留 since。",
                         "She started teaching in 2010.", "用 since 2010 改写",
                         ["She has taught since 2010."],
                         "started → has taught since 2010。", 4, "for_since"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.pres_perfect.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PRES-PERFECT", title="现在完成时",
        stage="junior", cefr="B1", grade="初三", category="tense",
        summary="have/has + 过去分词、for 与 since、already/yet/ever/never、与一般过去时的分工。",
        legacy_id="grammar-pres-perfect", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PC",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PRES-PERFECT-LIVE",
        pack_title="现在完成时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：现在完成时", out=Path(args.out))
