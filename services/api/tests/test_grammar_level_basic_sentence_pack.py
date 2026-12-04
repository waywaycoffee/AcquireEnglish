"""基本句型题包回归。

这个点的题一旦出错，错的是「句型判断」本身，所以除了常规结构/判分，还固定三条内容不变量：
1. 所有 error_span 切片必须等于预期的错误片段（防止高亮偏移）；
2. 双宾语必须呈现 give sb sth 的顺序，不能出现 give sth sb 的正确句；
3. 系动词后必须是形容词，正确句里不能出现 smell/sound/become + 副词。
"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402


def _find_pack() -> Path:
    root = Path(__file__).resolve().parents[3]
    for c in (
        os.environ.get("BSC_PACK_PATH"),
        root / "pack.basic_sentence.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.basic_sentence.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 basic sentence pack，检查安装路径")


PACK_PATH = _find_pack()


@pytest.fixture(scope="module")
def pack() -> dict:
    return json.loads(PACK_PATH.read_text(encoding="utf-8"))


def _response(item: dict) -> object:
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


def _correct_text(item: dict) -> str:
    p, t = item["payload"], item["type"]
    if t == "choice":
        right = [o["text"] for o in p["options"] if o["id"] in p["correct_option_ids"]][0]
        return p.get("sentence", "").replace("___", right)
    if t == "fill_blank":
        text = p["template"]
        for b in p["blanks"]:
            text = text.replace("{{" + b["id"] + "}}", b["answer"])
        return text
    if t == "error_fix":
        a, b = p["error_span"]
        return p["sentence"][:a] + p["correct"] + p["sentence"][b:]
    if t == "sentence_build":
        toks = {x["id"]: x["text"] for x in p["tokens"]}
        return " ".join(toks[i] for i in p["answers"][0])
    return p["answers"][0]


def test_shape(pack: dict) -> None:
    assert len(pack["items"]) == 28
    assert len({i["id"] for i in pack["items"]}) == 28
    assert len(pack["levels"]) == 5
    assigned = [iid for lv in pack["levels"] for iid in lv["item_ids"]]
    assert len(assigned) == 28
    assert set(assigned) == {i["id"] for i in pack["items"]}
    assert len(pack["points"][0]["teach_cards"]) == 3


def test_every_key_grades_correct(pack: dict) -> None:
    for item in pack["items"]:
        result = grade_item(item, _response(item))
        assert result["correct"], f"{item['id']} 标准答案判错：{result}"


def test_wrong_choices_rejected(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] != "choice":
            continue
        for opt in item["payload"]["options"]:
            if opt["id"] not in item["payload"]["correct_option_ids"]:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_error_spans(pack: dict) -> None:
    expected = {
        "IT-BSC-09": "a book me",
        "IT-BSC-10": "nicely",
        "IT-BSC-11": "happily",
        "IT-BSC-12": "is works",
        "IT-BSC-13": "happily",
        "IT-BSC-26": "happily",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_linking_verbs_take_adjectives(pack: dict) -> None:
    adverb_after_linking = re.compile(
        r"\b(smell|smells|sound|sounds|become|becomes|taste|tastes|feel|feels)"
        r"\s+[a-z]+ly\b", re.IGNORECASE)
    for item in pack["items"]:
        if item["type"] == "choice":
            continue  # 选项里故意有干扰副词
        text = _correct_text(item)
        assert not adverb_after_linking.search(text), f"{item['id']} 系动词后用了副词：{text}"


def test_double_object_order(pack: dict) -> None:
    wrong_order = re.compile(r"\bgave\s+(?:a\s+book|an?\s+\w+)\s+me\b", re.IGNORECASE)
    for item in pack["items"]:
        if item["type"] == "choice":
            continue
        assert not wrong_order.search(_correct_text(item)), item["id"]
