"""倒装题包（G-INVERSION）的不变量回归测试。

五条不变量：
1. 否定词（never / seldom / little / hardly / no sooner / not until）在句首时，后面必须紧跟助动词；
2. hardly…when、no sooner…than 的搭配不能互换；
3. only + 状语前置后，主句必须倒装；
4. 虚拟倒装只能以 Were / Had / Should 开头，且不能同时保留 if；
5. 标准答案全部判对，干扰项全部判错。
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

PACK = Path(__file__).resolve().parents[1] / "data" / "grammar_level" / "pack.inversion.json"

AUX = r"(do|does|did|have|has|had|can|could|will|would|should|is|are|was|were|am)"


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
    assert p["points"][0]["category"] == "special"


def test_negative_requires_aux():
    bad = re.compile(r"^(Never|Seldom|Little|Hardly|Nowhere|Rarely)\s+"
                     r"(I|he|she|it|they|we|you|Tom)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text.strip()), f"{iid}: 否定词后没倒装 → {text}"


def test_conjunction_pairs():
    for iid, text in correct_texts(pack()):
        assert not re.search(r"\bno sooner\b[^.]*\bwhen\b", text, re.I), \
            f"{iid}: no sooner 配了 when → {text}"
        assert not re.search(r"\bhardly\b[^.]*\bthan\b", text, re.I), \
            f"{iid}: hardly 配了 than → {text}"


def test_only_clause_inverted():
    bad = re.compile(r"^Only\b[^,]*\b(I|he|she|they|we|you)\s+\w+(ed|s)?\b", re.I)
    for iid, text in correct_texts(pack()):
        if iid == "IT-IN-19":  # 填空题只挖了助动词，模板里已经是倒装语序
            continue
        if re.search(r"^Only\b", text.strip(), re.I) and re.search(r"\b(can|did|does|do|will|have|had)\b",
                                                                  text, re.I):
            assert not bad.search(text.strip()) or re.search(AUX + r"\s+\w+", text, re.I), \
                f"{iid}: only 前置后没倒装 → {text}"


def test_virtual_inversion_starts_with_aux():
    for iid, text in correct_texts(pack()):
        if re.search(r"\bI would accept it\b|\bwe would stay at home\b", text):
            assert re.match(r"^(Were|Had|Should)\b", text.strip()), \
                f"{iid}: 虚拟倒装不是 Were/Had/Should 开头 → {text}"
            assert not re.search(r"^If\b", text.strip()), f"{iid}: 倒装后又加了 if → {text}"


def test_so_neither_echo_inverted():
    for iid, text in correct_texts(pack()):
        if iid in {"IT-IN-07", "IT-IN-13", "IT-IN-22"}:
            assert re.search(r"\b(So|Neither)\s+" + AUX + r"\b", text), \
                f"{iid}: so/neither 呼应没倒装 → {text}"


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
    assert all(i.startswith("IT-IN-") for i in ids)
    assert all(it["tags"][0] == "error_kind:inversion" for it in p["items"])
