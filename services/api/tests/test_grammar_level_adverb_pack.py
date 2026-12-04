"""副词题包（G-ADVERB）的语法不变量回归测试。

六条不变量：
1. enough 修饰形容词必须后置，不能写成 enough + 形容词；
2. 比较级只能用 much / far / a lot 修饰，不能出现 very + 比较级；
3. 修饰动词要用 well，不能是 did good / sings beautiful；
4. however / therefore 是连接副词，正确答案里不许用“逗号 + however + 句子”；
5. weather 这类不可数名词前不许加 such a；
6. 标准答案全部判对，选择题干扰项全部判错。
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = Path(__file__).resolve().parents[1] / "data" / "grammar_level" / "pack.adverb.json"


def pack() -> dict:
    return json.loads(PACK.read_text(encoding="utf-8"))


def correct_texts(p: dict):
    for it in p["items"]:
        pl, typ = it["payload"], it["type"]
        if typ == "choice":
            picks = set(pl["correct_option_ids"])
            for opt in pl["options"]:
                if opt["id"] in picks:
                    yield it["id"], pl.get("sentence", "").replace("___", opt["text"])
        elif typ == "fill_blank":
            text = pl["template"]
            for b in pl["blanks"]:
                text = text.replace("{{" + b["id"] + "}}", b["answer"])
            yield it["id"], text
        elif typ == "sentence_build":
            toks = {t["id"]: t["text"] for t in pl["tokens"]}
            for ans in pl["answers"]:
                yield it["id"], " ".join(toks[t] for t in ans)
        elif typ in ("transform", "translate"):
            for a in pl["answers"]:
                yield it["id"], a
        elif typ == "error_fix":
            a, b = pl["error_span"]
            yield it["id"], pl["sentence"][:a] + pl["correct"] + pl["sentence"][b:]


def _response(item: dict):
    p, t = item["payload"], item["type"]
    if t == "choice":
        return p["correct_option_ids"]
    if t == "fill_blank":
        return {b["id"]: b["answer"] for b in p["blanks"]}
    if t == "error_fix":
        return {"span": p["error_span"], "replacement": p["correct"]}
    if t == "sentence_build":
        return p["answers"][0]
    return p["answers"][0]


def test_point_shape():
    p = pack()
    assert p["points"][0]["source_ref"] == "chapter-08"
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28


def test_enough_postposed():
    bad = re.compile(r"\benough\s+(big|old|heavy|warm|fast|tall)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: enough 位置错 → {text}"


def test_comparative_not_very():
    bad = re.compile(r"\bvery\s+(faster|taller|more|better|worse|bigger|heavier)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: very 修饰比较级 → {text}"


def test_adjective_not_modifying_verb():
    bad = re.compile(
        r"\b(sings|speaks|did|plays|runs|works|dances)\s+(beautiful|good|nice|wonderful)\b|"
        r"\b(beautiful|good)\s+(English|in the exam)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 用形容词修饰动词 → {text}"


def test_conjunctive_adverb_punctuation():
    """however / therefore 前面必须是句号或分号，不能是逗号。"""
    bad = re.compile(r",\s*(however|therefore)\s*,", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 逗号 + however/therefore → {text}"


def test_uncountable_without_such_a():
    bad = re.compile(r"\bsuch\s+a\s+(beautiful\s+)?(weather|news|information|advice)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 不可数名词加了 such a → {text}"


def test_grading_all_correct():
    for item in pack()["items"]:
        result = grade_item(item, _response(item))
        assert result["correct"], f"{item['id']} 标准答案判错：{result}"


def test_wrong_choices_rejected():
    for item in pack()["items"]:
        if item["type"] != "choice":
            continue
        for opt in item["payload"]["options"]:
            if opt["id"] not in item["payload"]["correct_option_ids"]:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_ids():
    p = pack()
    ids = [it["id"] for it in p["items"]]
    assert len(ids) == len(set(ids)) == 28
    assert all(i.startswith("IT-AV-") for i in ids)
    assert all(it["tags"][0] == "error_kind:adverb" for it in p["items"])
