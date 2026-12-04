"""主谓一致题包的内容回归。

三件事必须每次改题都过：
1. 结构：28 题全部挂到关卡上，没有孤立题、没有重复 id；
2. 判题：把标准答案喂给真实判题器，必须全对（防止答案写错、错字区间错位）；
3. 诊断：每道 error_fix 的错处，本地主谓一致检查器必须指向同一区间，
   否则学生看到的高亮和判题理由会对不上。
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.agreement import check as agreement_check  # noqa: E402
from grammar_level.grading import grade_item  # noqa: E402

def _find_pack() -> Path:
    """套件内跑在 kit 根目录；装进仓库后跑在 apps/mobile/assets 下。两处都认。"""
    root = Path(__file__).resolve().parents[3]
    candidates = [
        os.environ.get("GRAMMAR_PACK_PATH"),
        root / "pack.agreement.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.agreement.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.live.json",
    ]
    for c in candidates:
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 agreement pack，检查安装路径")


PACK_PATH = _find_pack()


@pytest.fixture(scope="module")
def pack() -> dict:
    return json.loads(PACK_PATH.read_text(encoding="utf-8"))


def _response(item: dict) -> object:
    p = item["payload"]
    t = item["type"]
    if t == "choice":
        return p["correct_option_ids"]
    if t == "fill_blank":
        return {b["id"]: b["answer"] for b in p["blanks"]}
    if t == "error_fix":
        return {"span": p["error_span"], "replacement": p["correct"]}
    if t == "sentence_build":
        return p["answers"][0]
    return p["answers"][0]


def test_shape(pack: dict) -> None:
    assert len(pack["points"]) == 1
    assert len(pack["items"]) == 28
    assert len({i["id"] for i in pack["items"]}) == 28
    assert len({lv["id"] for lv in pack["levels"]}) == 5

    assigned = [iid for lv in pack["levels"] for iid in lv["item_ids"]]
    assert len(assigned) == 28
    assert set(assigned) == {i["id"] for i in pack["items"]}

    for lv in pack["levels"]:
        if lv["kind"] == "teach":
            assert lv["item_ids"] == []
        else:
            assert 5 <= len(lv["item_ids"]) <= 8, lv["id"]

    point = pack["points"][0]
    assert point["level_ids"] == [lv["id"] for lv in pack["levels"]]
    assert len(point["teach_cards"]) == 3
    for card in point["teach_cards"]:
        assert card["body_md"].strip()
        assert card["pitfall"].strip()


def test_every_key_grades_correct(pack: dict) -> None:
    for item in pack["items"]:
        result = grade_item(item, _response(item))
        assert result["correct"], f"{item['id']} 标准答案判错：{result}"
        assert result["score"] == 1.0


def test_wrong_answer_is_rejected(pack: dict) -> None:
    choice = next(i for i in pack["items"] if i["type"] == "choice")
    wrong = next(o["id"] for o in choice["payload"]["options"]
                 if o["id"] not in choice["payload"]["correct_option_ids"])
    assert not grade_item(choice, [wrong])["correct"]

    err = next(i for i in pack["items"] if i["type"] == "error_fix")
    assert not grade_item(
        err, {"span": err["payload"]["error_span"], "replacement": "zzz"}
    )["correct"]


def test_error_spans_point_at_same_place_as_checker(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        expected = tuple(p["error_span"])
        hits = [i for i in agreement_check(p["sentence"])
                if (i["start"], i["end"]) == expected]
        assert hits, f"{item['id']} 检查器未指向 {expected}"
        assert hits[0]["suggestions"][0].lower() == p["correct"].lower()


def test_news_is_singular() -> None:
    issues = agreement_check("The news are very good today.")
    assert issues and issues[0]["suggestions"] == ["is"]
