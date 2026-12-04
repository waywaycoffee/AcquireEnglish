"""形容词从句简化题包（G-ADJECTIVE-CLAUSE-REDUCTION）的不变量回归测试。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = (Path(__file__).resolve().parents[1] / "data" / "grammar_level"
        / "pack.adjective_clause_reduction.json")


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


def test_no_relative_word_left():
    """简化后的答案里不许残留 who / which / that + 分词。"""
    bad = re.compile(r"\b(who|which|that)\s+\w+(ing|ed|en)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 关系词没删干净 → {text}"


def test_no_relative_plus_predicate():
    """也不许出现 The girl sings in the room 这种“谓语当定语”。"""
    bad = re.compile(r"\b(man|girl|boy|student|woman)\s+(sings|stands|danced|studied)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 谓语形式残留 → {text}"


def test_passive_slots_use_past_participle():
    passives = {"IT-AR-02", "IT-AR-04", "IT-AR-10", "IT-AR-18", "IT-AR-20",
                "IT-AR-22", "IT-AR-27"}
    for iid, text in correct_texts(pack()):
        if iid in passives:
            assert re.search(r"\b(written|made|built|discussed|invited|spoken)\b", text), \
                f"{iid}: 被动位置没用过去分词 → {text}"


def test_ordinal_takes_infinitive():
    for iid, text in correct_texts(pack()):
        if re.search(r"\b(the first|the only|the best way)\b", text, re.I):
            assert re.search(r"\bto\s+\w+", text), f"{iid}: 序数词/最高级后未用 to do → {text}"


def test_whose_not_reduced():
    """whose 结构必须保留关系词。"""
    p = pack()
    item = [it for it in p["items"] if it["id"] == "IT-AR-08"][0]
    correct = [o["text"] for o in item["payload"]["options"]
               if o["id"] in item["payload"]["correct_option_ids"]]
    assert correct == ["whose"]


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
    assert all(i.startswith("IT-AR-") for i in ids)
    assert all(it["tags"][0] == "error_kind:adj_clause_reduction" for it in p["items"])
