"""形容词题包（G-ADJECTIVE）的语法不变量回归测试。

约定：只看“正确答案”的表面文本，不看刻意写错的 error_fix 原句。
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = Path(__file__).resolve().parents[1] / "data" / "grammar_level" / "pack.adjective.json"


def pack() -> dict:
    return json.loads(PACK.read_text(encoding="utf-8"))


def correct_texts(p: dict):
    """产出 (item_id, 正确文本)，覆盖六种题型。"""
    for it in p["items"]:
        pl, typ = it["payload"], it["type"]
        if typ == "choice":
            picks = set(pl["correct_option_ids"])
            for opt in pl["options"]:
                if opt["id"] in picks:
                    yield it["id"], opt["text"]
        elif typ == "fill_blank":
            tmpl = pl["template"]
            for b in pl["blanks"]:
                tmpl = tmpl.replace("{{" + b["id"] + "}}", b["answer"])
            yield it["id"], tmpl
        elif typ == "sentence_build":
            tokens = {t["id"]: t["text"] for t in pl["tokens"]}
            for ans in pl["answers"]:
                yield it["id"], " ".join(tokens[t] for t in ans)
        elif typ in ("transform", "translate"):
            for a in pl["answers"]:
                yield it["id"], a
        elif typ == "error_fix":
            yield it["id"], pl["correct"]


def test_point_shape():
    p = pack()
    assert len(p["points"]) == 1
    assert p["points"][0]["source_ref"] == "chapter-07"
    assert len(p["levels"]) == 5
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]


def test_no_double_comparative():
    """不能既加 -er 又加 more，也不能用 very 修饰比较级。"""
    bad = re.compile(r"\b(more|most)\s+\w+(er|est)\b|\bvery\s+\w+er\b", re.IGNORECASE)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 比较级叠加 → {text}"


def test_superlative_takes_the():
    for iid, text in correct_texts(pack()):
        if " " not in text.strip():
            continue  # error_fix 的 correct 只给被替换的词，不是整句
        for m in re.finditer(r"\b(biggest|tallest|easiest|best|most interesting)\b", text, re.I):
            assert re.search(r"\bthe\s+" + m.group(1), text, re.I), \
                f"{iid}: 最高级缺 the → {text}"


def test_predicative_only_not_attributive():
    """afraid / asleep / alive / alone 不许直接放在名词前。"""
    bad = re.compile(
        r"\b(an?|the|this|that|my|his|her|their)\s+(asleep|afraid|alive|alone|awake)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 补语专用形容词被放在名词前 → {text}"


def test_adjective_order_chain():
    """顺序考点必须真的考到“大小→形状→材料”和“大小→新旧→颜色→材料”。"""
    p = pack()
    order_texts = [t for iid, t in correct_texts(p)
                   if "order" in next(i["tags"] for i in p["items"] if i["id"] == iid)]
    blob = " ".join(order_texts)
    assert "small round wooden" in blob, "缺少大小→形状→材料"
    assert "big old red brick" in blob, "缺少大小→新旧→颜色→材料"


def test_than_tail_not_empty():
    for iid, text in correct_texts(pack()):
        for m in re.finditer(r"\bthan\b([^.,;]*)", text):
            assert m.group(1).strip(), f"{iid}: than 后面空了"


def test_item_ids_unique_and_prefixed():
    p = pack()
    ids = [it["id"] for it in p["items"]]
    assert len(ids) == len(set(ids)) == 28
    assert all(i.startswith("IT-AJ-") for i in ids)
    assert all(it["tags"][0] == "error_kind:adjective" for it in p["items"])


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


def test_every_key_grades_correct():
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
