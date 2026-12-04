"""一般现在时（G-PRES-SIMPLE）题包：1 点 / 5 关 / 28 题。

原来的骨架版只有 4 关 8 题，这里按统一标准补齐到 5 关 28 题。
"""
from __future__ import annotations

import argparse
from pathlib import Path

from tense_pack_base import Builder, build_pack

POINT_ID = "G-PRES-SIMPLE"
b = Builder(POINT_ID, "error_kind:tense_pres_simple")

CARDS = [
    {
        "title": "一般现在时：习惯、事实、现在的状态",
        "body_md": "**三件事用一般现在时**：习惯（每天/经常）、客观事实、现在的状态。\n\n"
        "**be 动词**：I **am** / he, she, it **is** / you, we, they **are**\n"
        "- She **is** a teacher.  They **are** my friends.\n\n"
        "**实义动词**：主语是第三人称单数（he / she / it / 一个人名 / 一个东西）时，动词加 -s / -es：\n"
        "- I **play** basketball. → He **plays** basketball.\n"
        "- watch → watch**es**，go → go**es**，study → stud**ies**，have → **has**\n\n"
        "**频率副词**：always / usually / often / sometimes / never，放在实义动词前、be 动词后：\n"
        "- He **often** goes to the library.  He **is** often late.",
        "examples": [
            {"en": "She is a teacher.", "zh": "她是老师。"},
            {"en": "He plays basketball every day.", "zh": "他每天打篮球。"},
            {"en": "The sun rises in the east.", "zh": "太阳从东方升起。"},
        ],
        "pitfall": "第三人称单数最容易漏 -s：He go → He goes。",
    },
    {
        "title": "否定与疑问：借 do / does，动词回原形",
        "body_md": "一般现在时的否定和疑问要**借 do / does**，借了之后动词**回到原形**：\n\n"
        "**否定**\n"
        "- I / you / we / they **don't** play.\n"
        "- he / she / it **doesn't** play.（不是 doesn't plays）\n\n"
        "**疑问**\n"
        "- **Do** you like coffee? — Yes, I do. / No, I don't.\n"
        "- **Does** she like coffee? — Yes, she does.\n"
        "- **特殊疑问**：**What does** he want?  **Where do** they live?\n\n"
        "**be 动词不走这条路**：直接提前或加 not——**Is** she a teacher? She **isn't** a teacher.",
        "examples": [
            {"en": "He doesn't play football.", "zh": "他不踢足球。"},
            {"en": "Does she like coffee?", "zh": "她喜欢咖啡吗？"},
            {"en": "Where do they live?", "zh": "他们住在哪里？"},
        ],
        "pitfall": "doesn't / does 后面不能再用三单形式：doesn't plays、Does she likes 都是错的。",
    },
    {
        "title": "三单变化规则与高频时间标志",
        "body_md": "**三单 -s 的五条规则**\n"
        "1. 一般加 -s：work → works\n"
        "2. 以 s / x / sh / ch / o 结尾加 -es：miss → misses，fix → fixes，watch → watches，go → goes\n"
        "3. 辅音字母 + y，变 y 为 i 加 -es：study → studies，carry → carries\n"
        "4. 元音字母 + y 直接加 -s：play → plays，buy → buys\n"
        "5. 特殊：have → has，be → is\n\n"
        "**高频时间标志**：every day / on Sundays / usually / often / sometimes / never / "
        "once a week / in the morning。\n\n"
        "**客观真理永远用一般现在时**：The earth **goes** around the sun.",
        "examples": [
            {"en": "He watches TV on Sundays.", "zh": "他周日看电视。"},
            {"en": "She studies English every day.", "zh": "她每天学英语。"},
            {"en": "The earth goes around the sun.", "zh": "地球绕着太阳转。"},
        ],
        "pitfall": "study 的三单是 studies，不是 studys；play 的是 plays，不是 plaies。",
    },
]

items = []
items.append(b.choice("IT-PS-01", "选出正确的形式。", "My sister ___ to school by bus.",
                      [("a", "go"), ("b", "goes"), ("c", "going"), ("d", "gone")],
                      ["b"], "my sister 是三单，go → goes。", 1, "third_person"))
items.append(b.choice("IT-PS-02", "选出正确的形式。", "They ___ football after school.",
                      [("a", "plays"), ("b", "play"), ("c", "is playing"), ("d", "played")],
                      ["b"], "they 是复数，用原形。", 1, "plural"))
items.append(b.fill("IT-PS-03", "用括号里的词的正确形式填空。",
                    "He {{b1}} TV every evening.", "watches", "(watch)",
                    "watch 以 ch 结尾，三单加 -es。", 2, "third_person"))
items.append(b.choice("IT-PS-04", "选出正确的形式。", "___ she like music?",
                      [("a", "Do"), ("b", "Does"), ("c", "Is"), ("d", "Are")],
                      ["b"], "she + 实义动词 like，疑问借 does。", 2, "question"))
items.append(b.choice("IT-PS-05", "选出正确的形式。", "He ___ like carrots.",
                      [("a", "doesn't"), ("b", "don't"), ("c", "isn't"), ("d", "not")],
                      ["a"], "he 用 doesn't。", 1, "negative"))
items.append(b.fill("IT-PS-06", "用括号里的词的正确形式填空。",
                    "The sun {{b1}} in the east.", "rises", "(rise)",
                    "客观真理用一般现在时，三单加 -s。", 2, "fact"))
items.append(b.choice("IT-PS-07", "选出正确的形式。", "My parents ___ in Guangzhou.",
                      [("a", "lives"), ("b", "live"), ("c", "is living"), ("d", "lived")],
                      ["b"], "parents 是复数，用原形。", 1, "plural"))
items.append(b.fill("IT-PS-08", "用括号里的词的正确形式填空。",
                    "She {{b1}} English every morning.", "studies", "(study)",
                    "辅音 + y 变 i 加 -es。", 2, "third_person"))

items.append(b.error_fix("IT-PS-09", "句中有一处形式错误，改正它。",
                         "He go to school by bike.", "go", "goes", "三单要加 -es。", 1, "third_person"))
items.append(b.error_fix("IT-PS-10", "句中有一处形式错误，改正它。",
                         "She doesn't likes tea.", "likes", "like", "doesn't 后面用原形。", 2, "negative"))
items.append(b.error_fix("IT-PS-11", "句中有一处形式错误，改正它。",
                         "Does he plays basketball?", "plays", "play", "Does 后面用原形。", 2, "question"))
items.append(b.error_fix("IT-PS-12", "句中有一处形式错误，改正它。",
                         "My brother studys very hard.", "studys", "studies", "辅音 + y 变 i 加 -es。", 2, "third_person"))
items.append(b.error_fix("IT-PS-13", "句中有一处形式错误，改正它。",
                         "They doesn't live here.", "doesn't", "don't", "they 用 don't。", 1, "negative"))

items.append(b.build("IT-PS-14", "把词块排成一句通顺的英文。",
                     [("t1", "He"), ("t2", "plays"), ("t3", "basketball"), ("t4", "every"),
                      ("t5", "day"), ("t6", "play")],
                     ["t1", "t2", "t3", "t4", "t5"],
                     "他每天打篮球。", "every day 是习惯，用一般现在时三单。", 2, "third_person"))
items.append(b.build("IT-PS-15", "把词块排成一句通顺的英文。",
                     [("t1", "Does"), ("t2", "she"), ("t3", "like"), ("t4", "coffee"),
                      ("t5", "likes")],
                     ["t1", "t2", "t3", "t4"],
                     "她喜欢咖啡吗？", "Does 后面用原形 like。", 2, "question"))
items.append(b.build("IT-PS-16", "把词块排成一句通顺的英文。",
                     [("t1", "The"), ("t2", "earth"), ("t3", "goes"), ("t4", "around"),
                      ("t5", "the"), ("t6", "sun"), ("t7", "go")],
                     ["t1", "t2", "t3", "t4", "t5", "t6"],
                     "地球绕着太阳转。", "客观真理用一般现在时。", 2, "fact"))

items.append(b.transform("IT-PS-17", "把句子改成第三人称单数。",
                         "I play the piano every day.", "主语改为 He",
                         ["He plays the piano every day."],
                         "play → plays。", 2, "transform"))
items.append(b.transform("IT-PS-18", "把句子改成否定句。",
                         "She goes to school by bus.", "改成否定",
                         ["She doesn't go to school by bus."],
                         "借用 doesn't，动词回原形。", 3, "negative"))
items.append(b.transform("IT-PS-19", "把句子改成一般疑问句。",
                         "They live in Beijing.", "改成一般疑问句",
                         ["Do they live in Beijing?"],
                         "they 用 Do 提前。", 3, "question"))
items.append(b.fill("IT-PS-20", "填入正确的词。",
                    "What {{b1}} he want for his birthday?", "does", "特殊疑问",
                    "he + 实义动词，特殊疑问借 does。", 3, "question"))
items.append(b.choice("IT-PS-21", "选出正确的形式。",
                      "He ___ late for class.",
                      [("a", "never is"), ("b", "is never"), ("c", "never be"), ("d", "be never")],
                      ["b"], "频率副词放在 be 动词后。", 3, "adverb_order"))
items.append(b.translate("IT-PS-22", "翻译成英文。", "我妈妈每天六点起床。",
                         ["My mother gets up at six every day."],
                         ["gets", "every day"], ["get up at six every day"],
                         "my mother 是三单，get → gets。", 3, "translate"))

items.append(b.choice("IT-PS-23", "选出正确的形式。",
                      "My father ___ newspapers in the morning.",
                      [("a", "read"), ("b", "reads"), ("c", "reading"), ("d", "is read")],
                      ["b"], "my father 三单，read → reads。", 2, "third_person"))
items.append(b.error_fix("IT-PS-24", "句中有一处形式错误，改正它。",
                         "Does your sister has a bike?", "has", "have", "Does 后面用原形 have。", 3, "question"))
items.append(b.translate("IT-PS-25", "翻译成英文。", "他们周日不打篮球。",
                         ["They don't play basketball on Sundays."],
                         ["don't", "play"], ["doesn't play"],
                         "they 用 don't，动词原形。", 3, "translate"))
items.append(b.fill("IT-PS-26", "用括号里的词的正确形式填空。",
                    "Water {{b1}} at 100 degrees.", "boils", "(boil)",
                    "客观事实，三单加 -s。", 2, "fact"))
items.append(b.choice("IT-PS-27", "选出正确的形式。",
                      "How often ___ she go swimming?",
                      [("a", "do"), ("b", "does"), ("c", "is"), ("d", "are")],
                      ["b"], "she + 实义动词 go，用 does。", 3, "question"))
items.append(b.transform("IT-PS-28", "改成一般疑问句并保持三单。",
                         "He has two brothers.", "改成一般疑问句",
                         ["Does he have two brothers?"],
                         "has 借 does 后回原形 have。", 4, "question"))

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).with_name("pack.pres_simple.live.json")))
    args = ap.parse_args()
    build_pack(
        point_id=POINT_ID, code="TENSE-PRES-SIMPLE", title="一般现在时",
        stage="junior", cefr="A2", grade="初一", category="tense",
        summary="be 与实义动词、三单 -s 规则、do/does 的否定与疑问、频率副词位置。",
        legacy_id="grammar-pres-simple", source_ref="tense-split",
        cards=CARDS, items=items, level_prefix="L-PS",
        unit_title="动词时态（拆分版）", pack_id="AE-GRAMMAR-PRES-SIMPLE-LIVE",
        pack_title="一般现在时（1 点 / 5 关 / 28 题）",
        edition="时态拆分包：一般现在时", out=Path(args.out))
