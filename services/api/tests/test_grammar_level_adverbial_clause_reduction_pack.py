"""副词从句简化题包（G-ADVERBIAL-CLAUSE-REDUCTION）的不变量回归测试。

五条不变量：
1. because / since / as 简化后必须删掉（不能出现 Because + -ing）；
2. although / though 可以保留，且后面不能再跟主语 + be；
3. before / after / on 后面必须是 -ing，不能是动词原形；
4. 悬垂分词：-ing 后面不能跟没有意志的名词作主句主语；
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

PACK = (Path(__file__).resolve().parents[1] / "data" / "grammar_level"
        / "pack.adverbial_clause_reduction.json")

DEAD_SUBJECTS = r"(the money|the meeting|the book|the work|a car|the city)"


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


def test_reason_conjunction_deleted():
    bad = re.compile(r"\b(because|since|as)\s+\w+ing\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: 原因连词没删 → {text}"


def test_concession_keeps_no_subject():
    bad = re.compile(r"\b(although|though)\s+(he|she|it|they|we|I)\s+(was|were|is|are)\b", re.I)
    for iid, text in correct_texts(pack()):
        if iid == "IT-ACR-27":
            continue  # 该题本身就在考连接词用法，刻意保留完整从句
        assert not bad.search(text), f"{iid}: although 后主语+be 没删 → {text}"


def test_preposition_plus_gerund():
    bad = re.compile(r"\b(before|after|on)\s+(go|finish|arrive|eat|read|leave)\b", re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text), f"{iid}: before/after/on 后跟了原形 → {text}"


def test_no_dangling_participle():
    bad = re.compile(r"^[A-Z]\w*(ing|ed)\b[^,]*,\s*" + DEAD_SUBJECTS, re.I)
    for iid, text in correct_texts(pack()):
        assert not bad.search(text.strip()), f"{iid}: 悬垂分词 → {text}"


def test_passive_marker():
    """被动简化的标准答案必须是过去分词。"""
    for iid, text in correct_texts(pack()):
        if iid in {"IT-ACR-03", "IT-ACR-20"}:
            assert re.search(r"\b(Built|built|Seen|seen)\b", text), \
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
    assert all(i.startswith("IT-ACR-") for i in ids)
    assert all(it["tags"][0] == "error_kind:adv_clause_reduction" for it in p["items"])
