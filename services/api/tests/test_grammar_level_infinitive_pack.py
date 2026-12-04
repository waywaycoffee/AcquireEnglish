"""不定式题包回归。

除了常规结构/判分，固定三条容易出错的语法不变量：
1. `not to do` 的顺序：正确句里不能出现 `to not`；
2. 使役/感官动词后的裸不定式：make/let/have 后不能紧跟 `to`；
3. 被动还原：`be made to do` 必须带 `to`。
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
        os.environ.get("INF_PACK_PATH"),
        root / "pack.infinitive.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.infinitive.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 infinitive pack，检查安装路径")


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
        "IT-INF-09": "go",
        "IT-INF-10": "to not",
        "IT-INF-11": "to read",
        "IT-INF-12": "to eating",
        "IT-INF-13": "don't be",
        "IT-INF-26": "to not",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_negative_infinitive_word_order(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] == "choice":
            continue
        text = _correct_text(item)
        assert not re.search(r"\bto\s+not\b", text, re.IGNORECASE), f"{item['id']}: {text}"


def test_bare_infinitive_after_make_and_let(pack: dict) -> None:
    wrong = re.compile(r"\b(make|made|makes|let|lets|have|had)\s+(us|me|him|her|them|it)\s+to\b",
                       re.IGNORECASE)
    for item in pack["items"]:
        if item["type"] == "choice":
            continue
        text = _correct_text(item)
        assert not wrong.search(text), f"{item['id']}: 使役动词后多加了 to → {text}"


def test_passive_make_keeps_to(pack: dict) -> None:
    texts = [_correct_text(i).lower() for i in pack["items"]]
    assert any("was made to" in t for t in texts), "缺少 be made to do 的被动样本"
