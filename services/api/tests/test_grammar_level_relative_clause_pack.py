"""定语从句题包回归。

六条固定不变量（后续改题退化会直接红）：
1. 介词后不许用 that：in that / with that / to that / of that 一律不许出现；
2. 逗号后的非限制性从句不许用 that；
3. 只能用 that 的四类先行词必须真的考到（everything / the only / 最高级 / nothing）；
4. whose 后面必须紧跟名词，不能悬空；
5. 不许出现 the way how / the reason why he gave 这类结构错配；
6. 每道选择题的干扰项都必须判错。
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
        os.environ.get("RC_PACK_PATH"),
        root / "pack.relative_clause.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.relative_clause.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 relative_clause pack，检查安装路径")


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
        "IT-RC-09": "who he",
        "IT-RC-10": "who",
        "IT-RC-11": "which",
        "IT-RC-12": "which",
        "IT-RC-13": "that",
        "IT-RC-25": "which",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_no_that_after_preposition(pack: dict) -> None:
    pattern = re.compile(r"\b(in|with|to|of|for|about|on|at)\s+that\b", re.IGNORECASE)
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: 介词后用了 that → {text}"


def test_no_that_in_non_restrictive(pack: dict) -> None:
    pattern = re.compile(r",\s*that\b", re.IGNORECASE)
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: 非限制性从句用了 that → {text}"


def test_that_only_cases(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack))
    assert "Everything that" in texts
    assert "the only person that" in texts
    assert "the best film that" in texts
    assert "nothing that" in texts


def test_whose_takes_noun(pack: dict) -> None:
    for iid, text in _all_correct_texts(pack):
        for m in re.finditer(r"\bwhose\b", text, re.I):
            tail = text[m.end():].strip()
            assert tail, f"{iid}: whose 后面没有名词 → {text}"


def test_reason_and_way(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack)).lower()
    assert "the reason why he was late" in texts
    assert "the reason that he gave" in texts
    assert "the way how" not in texts
    assert "the reason why he gave" not in texts
