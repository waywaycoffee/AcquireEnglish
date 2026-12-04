"""从句简化通则题包（G-CLAUSE-REDUCTION-GENERAL）的不变量回归测试。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = (Path(__file__).resolve().parents[1] / "data" / "grammar_level"
        / "pack.clause_reduction_general.json")

# 这些名词没有“意志”，不能当 -ing 的逻辑主语
DEAD_SUBJECTS = r"(the meeting|the money|a car|the city|the book|the window|the work)"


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
    assert p["points"][0]["source_ref"] == "chapter-06"
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28


def test_negation_precedes_participle():
    """否定分词必须是 Not + -ing，不能是 Not + 原形。"""
    bad = re.compile(r"\bNot\s+(know|see|understand|finish|hear)\b(?!ing)")
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 否定分词写成原形 → {text}"


def test_no_dangling_dead_subject():
    """-ing 短语后面不能跟没有意志的主语（悬垂分词）。"""
    bad = re.compile(r"^[A-Z]\w*ing\b[^,]*,\s*" + DEAD_SUBJECTS, re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text.strip()), f"{iid}: 悬垂分词 → {text}"


def test_having_takes_past_participle():
    for iid, text in correct_texts(pack()):
        for m in re.finditer(r"\bHaving\s+(\w+)", text):
            verb = m.group(1).lower()
            assert verb in {"finished", "read", "seen", "opened", "been", "heard",
                            "written", "done", "eaten", "warned"}, \
                f"{iid}: having 后不是过去分词 → {text}"


def test_be_verb_dropped():
    """简化后不许残留 when he was young 这类 be 结构。"""
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\b(when|while|if)\s+(he|she|it|they)\s+(was|were|is|are)\b",
                             text, re.I), f"{iid}: be 动词没删 → {text}"


def test_passive_uses_past_participle():
    """被动简化的标准答案必须用 -ed/-en 形式，不能是 -ing。"""
    p = pack()
    passives = {"IT-CR-01", "IT-CR-05", "IT-CR-20", "IT-CR-26", "IT-CR-27"}
    for iid, text in correct_texts(p):
        if iid in passives:
            assert re.search(r"\b(Seen|Built|built|written)\b", text), \
                f"{iid}: 被动没用过去分词 → {text}"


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
    assert all(i.startswith("IT-CR-") for i in ids)
    assert all(it["tags"][0] == "error_kind:reduction" for it in p["items"])
