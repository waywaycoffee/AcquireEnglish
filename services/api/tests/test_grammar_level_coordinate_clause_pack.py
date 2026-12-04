"""对等连接词题包（G-COORDINATE-CLAUSE）的语法不变量回归测试。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = (Path(__file__).resolve().parents[1] / "data" / "grammar_level"
        / "pack.coordinate_clause.json")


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
    assert p["points"][0]["source_ref"] == "chapter-15"
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28


def test_no_double_negative_with_neither():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"neither[^.]*\b(not|n't)\b", text, re.I), \
            f"{iid}: neither 后重复否定 → {text}"


def test_proximity_agreement():
    """就近原则：or / nor / but also 后面紧跟的主语决定谓语。"""
    p = pack()
    rules = {
        "IT-CO-06": r"\bam\b",      # not only he but also I am
        "IT-CO-07": r"\bis\b",      # either you or he is
        "IT-CO-13": r"\bam\b",      # either you or I am
        "IT-CO-24": r"\bhave\b",    # parents have
        "IT-CO-28": r"\bare\b",     # friends are
    }
    for iid, text in correct_texts(p):
        if iid in rules:
            assert re.search(rules[iid], text), f"{iid}: 就近原则错 → {text}"


def test_parallel_structure():
    """连接词两边不许混用不定式和动名词。"""
    bad = re.compile(r"\b(singing|dancing|swimming|running)\s+and\s+to\s+\w+", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 平行结构被破坏 → {text}"


def test_no_comma_splice():
    """逗号拼接必须被修掉：只剩逗号的写成要有 so / 分号 / 其他连词。"""
    target = {iid: text for iid, text in correct_texts(pack()) if iid == "IT-CO-12"}
    assert target, "找不到逗号拼接题"
    text = target["IT-CO-12"]
    assert re.search(r",\s*so\b", text) or ";" in text, f"逗号拼接未修好 → {text}"


def test_both_and_plural_verb():
    # 只查 both…and 连接“两个主语”的情况；连接两个形容词时用单数是正常的。
    bad = re.compile(r"\bboth\s+\w+\s+and\s+\w+\s+(is|was|has)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: both…and 连接主语却用了单数谓语 → {text}"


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
    assert all(i.startswith("IT-CO-") for i in ids)
    assert all(it["tags"][0] == "error_kind:coordination" for it in p["items"])
