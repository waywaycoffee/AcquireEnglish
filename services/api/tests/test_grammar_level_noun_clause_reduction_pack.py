"""名词从句简化题包（G-NOUN-CLAUSE-REDUCTION）的不变量回归测试。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = (Path(__file__).resolve().parents[1] / "data" / "grammar_level"
        / "pack.noun_clause_reduction.json")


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
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28


def test_gerund_subject_uses_possessive():
    """动名词作主语时，逻辑主语不能是主格或宾格。"""
    bad = re.compile(r"^(He|Him|She|Her|They|Them|I|Me)\s+\w+ing\b")
    for iid, text in correct_texts(pack()):
        assert not bad.search(text.strip()), f"{iid}: 动名词主语格错 → {text}"


def test_to_be_not_to_do_with_adjective():
    for iid, text in correct_texts(pack()):
        if re.search(r"\b(honest|right|empty|a good teacher)\b", text):
            assert re.search(r"\bto be\b|\bis\b|\bwas\b", text), \
                f"{iid}: know/believe 类没接 to be → {text}"


def test_no_infinitive_after_suggest_insist():
    bad = re.compile(r"\b(suggest|insist on|insisted on)\s+to\s+\w+", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: suggest/insist on 后接了不定式 → {text}"


def test_appositive_keeps_that():
    for iid, text in correct_texts(pack()):
        if re.search(r"\b(the fact|the news|the possibility|the idea)\b", text, re.I):
            assert re.search(r"\b(the fact|the news|the possibility|the idea)\s+that\b",
                             text, re.I), f"{iid}: 同位语从句丢了 that → {text}"


def test_for_takes_object_pronoun():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\bfor\s+(we|he|she|they|I)\b", text, re.I), \
            f"{iid}: for 后面用了主格 → {text}"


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
    assert all(i.startswith("IT-NR-") for i in ids)
    assert all(it["tags"][0] == "error_kind:noun_clause_reduction" for it in p["items"])
