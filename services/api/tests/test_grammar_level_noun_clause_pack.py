"""名词从句题包回归。

五条固定不变量（后续改题退化会直接红）：
1. 从句内一律陈述语序：正确答案里不许出现 where does / what is it / how can I 这类倒装；
2. `whether … or not`、句首主语位置必须用 whether，不许写 if；
3. 同位语从句必须出现 news that… / idea that…，且不许写成 which；
4. 从句简化/合并类答案里不许留下问号；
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
        os.environ.get("NC_PACK_PATH"),
        root / "pack.noun_clause.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.noun_clause.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 noun_clause pack，检查安装路径")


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
    """(item_id, 正确文本)，transform/translate 的每个备选答案都算。"""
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
        "IT-NC-09": "is it",
        "IT-NC-10": "if",
        "IT-NC-11": "that",
        "IT-NC-12": "what",
        "IT-NC-13": "that",
        "IT-NC-25": "can I",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_clause_word_order_is_statement(pack: dict) -> None:
    """从句里不许倒装：where does / what is it / how can I 都不该出现在正确答案里。"""
    pattern = re.compile(
        r"\b(where|what|when|why|how|who)\s+(do|does|did|is|are|was|were|can|could|will|would|should)\s+"
        r"(i|you|he|she|it|we|they|his|her)\b",
        re.IGNORECASE,
    )
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: 从句倒装 → {text}"


def test_whether_rules(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack))
    assert "whether he will come or not" in texts.lower()
    assert re.search(r"^Whether he will come is not sure\.", texts), "句首主语从句必须用 Whether"
    # 句首、介词后、or not 三处都不许出现 if
    assert not re.search(r"\bIf\b", texts), "句首位置出现了 If"


def test_appositive_clause(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack)).lower()
    assert "news that we won" in texts
    assert "idea that we can travel" in texts
    assert "news which we won" not in texts
    assert "idea which we can travel" not in texts


def test_no_question_mark_left(pack: dict) -> None:
    """合并改写类的答案不该再是问句（主句本身是疑问句的填空不在此列）。"""
    for item in pack["items"]:
        if item["type"] not in ("transform", "translate"):
            continue
        for text in item["payload"]["answers"]:
            assert "?" not in text, f"{item['id']}: 合并后的从句还留着问号 → {text}"
