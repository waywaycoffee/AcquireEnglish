"""动名词题包回归。

三条固定不变量：
1. 介词后必须是 -ing（at / in / for / of / without）；
2. `look forward to` 与 `be used to` 的 to 是介词，后接 -ing；
3. remember / stop 的双义配对必须都出现在包里，否则这个点最核心的辨析没被考到。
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
        os.environ.get("GER_PACK_PATH"),
        root / "pack.gerund.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.gerund.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 gerund pack，检查安装路径")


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
        "IT-GER-09": "to listen",
        "IT-GER-10": "sing",
        "IT-GER-11": "to open",
        "IT-GER-12": "to read",
        "IT-GER-13": "see",
        "IT-GER-26": "get",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_prepositions_take_gerunds(pack: dict) -> None:
    pattern = re.compile(
        r"\b(at|in|for|of|without|about)\s+(sing|see|get|help|read|open|listen|learn|ask)\b",
        re.IGNORECASE)
    for item in pack["items"]:
        if item["type"] == "choice":
            continue
        text = _correct_text(item)
        assert not pattern.search(text), f"{item['id']}: 介词后用了原形 → {text}"


def test_preposition_to_cases(pack: dict) -> None:
    texts = " ".join(_correct_text(i) for i in pack["items"]).lower()
    assert "forward to seeing" in texts
    assert "used to getting" in texts


def test_meaning_shift_pairs_present(pack: dict) -> None:
    texts = " ".join(_correct_text(i) for i in pack["items"]).lower()
    assert "remember to lock" in texts
    assert "remembers locking" in texts
    assert "stopped to have" in texts
