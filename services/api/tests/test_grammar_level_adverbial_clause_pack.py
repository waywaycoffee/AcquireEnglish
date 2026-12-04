"""状语从句题包回归。

五条固定不变量（后续改题退化会直接红）：
1. 主将从现：when / if / as soon as / until / unless 等从句里不许出现 will；
2. because 与 so 不能同现、although / though 与 but 不能同现；
3. so 只跟形容词/副词，such 才跟名词短语（so + a/an + 名词 视为错误）；
4. not … until 结构必须存在，且 until 从句不许再加否定；
5. 每道选择题的干扰项都必须判错。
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
        os.environ.get("AC_PACK_PATH"),
        root / "pack.adverbial_clause.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.adverbial_clause.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 adverbial_clause pack，检查安装路径")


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


def _all_correct_texts(pack: dict) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for item in pack["items"]:
        if item["type"] in ("transform", "translate"):
            for ans in item["payload"]["answers"]:
                out.append((item["id"], ans))
        else:
            out.append((item["id"], _correct_text(item)))
    return out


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
        "IT-AC-09": "will get",
        "IT-AC-10": "has come",
        "IT-AC-11": "will stop",
        "IT-AC-12": "will arrive",
        "IT-AC-13": "don't finish",
        "IT-AC-25": "will not rain",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_main_future_sub_present(pack: dict) -> None:
    pattern = re.compile(
        r"\b(when|if|as soon as|until|before|after|unless|while)\s+"
        r"(i|you|he|she|it|we|they)\s+will\b",
        re.IGNORECASE,
    )
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: 主将从现被破坏 → {text}"


def test_no_double_conjunction(pack: dict) -> None:
    for iid, text in _all_correct_texts(pack):
        low = text.lower()
        if "because" in low:
            assert "so " not in low, f"{iid}: because 与 so 同现 → {text}"
        if "although" in low or "though" in low:
            assert " but " not in low, f"{iid}: although 与 but 同现 → {text}"


def test_so_such_distinction(pack: dict) -> None:
    for iid, text in _all_correct_texts(pack):
        assert not re.search(r"\bso\s+(a|an)\s+\w+", text, re.I), \
            f"{iid}: so + a/an + 名词 → {text}"
    texts = " ".join(t for _, t in _all_correct_texts(pack))
    assert "so heavy that" in texts
    assert "such a hot day" in texts
    assert "such fine weather" in texts


def test_not_until(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack)).lower()
    assert "didn't go to bed until" in texts
    assert "until you don't" not in texts
