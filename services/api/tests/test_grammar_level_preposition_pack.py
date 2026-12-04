"""介词题包（G-PREPOSITION）的语法不变量回归测试。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = Path(__file__).resolve().parents[1] / "data" / "grammar_level" / "pack.preposition.json"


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
    assert p["points"][0]["source_ref"] == "chapter-10"
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28


def test_no_bare_infinitive_after_prepositional_to():
    """look forward to / be used to 后面必须是 V-ing。"""
    bad = re.compile(r"\b(to|of|at|in)\s+(see|get|hear|go|do|swim|play)\s", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text + " "), f"{iid}: 介词后跟了动词原形 → {text}"


def test_despite_has_no_of():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\bDespite\s+of\b", text, re.I), f"{iid}: Despite of → {text}"


def test_since_point_for_duration():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\bsince\s+\w+\s+(hours|years|days|months)\b", text, re.I), \
            f"{iid}: since 跟了时间段 → {text}"
        assert not re.search(r"\bfor\s+(19|20)\d{2}\b", text), f"{iid}: for 跟了年份 → {text}"


def test_between_only_for_two():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\bamong\s+(his\s+)?two\b", text, re.I), \
            f"{iid}: 两者之间用了 among → {text}"


def test_time_preposition_grid():
    p = pack()
    texts = [t for _, t in correct_texts(p)]
    blob = " ".join(texts)
    assert "in 2010" in blob or "since 2010" in blob, "缺少年份类考点"
    assert "on May 5th" in blob, "缺少具体日期考点"
    assert "at six" in blob, "缺少钟点考点"
    assert "on monday morning" in blob.lower(), "缺少“某天的上午”考点"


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
    assert all(i.startswith("IT-PP-") for i in ids)
    assert all(it["tags"][0] == "error_kind:preposition" for it in p["items"])
