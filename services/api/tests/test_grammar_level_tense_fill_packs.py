"""五个补位时态包（进行/将来/过去进行/过去完成/完成进行）的回归测试。

统一检查：结构 1 点 5 关 28 题、标准答案全判对、干扰项全判错；
再按时态各钉一组“这一时态最容易写错的地方”。
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402

ROOT = Path(__file__).resolve().parents[1] / "data" / "grammar_level"

PACKS = {
    "pres_progressive": ("pack.pres_progressive.json", "IT-PRG-"),
    "future_simple": ("pack.future_simple.json", "IT-FU-"),
    "past_progressive": ("pack.past_progressive.json", "IT-PPA-"),
    "past_perfect": ("pack.past_perfect.json", "IT-PD-"),
    "perf_progressive": ("pack.perf_progressive.json", "IT-PCP-"),
}

PAST_PARTICIPLES = {
    "left", "gone", "begun", "eaten", "seen", "written", "read", "taken", "done",
    "been", "finished", "arrived", "met", "known", "lived", "worked", "started",
    "rained", "snowed", "waited", "cleaned", "prepared", "lost", "bought", "told",
    "got", "gotten", "made", "come", "heard", "found", "sent", "kept",
    "run", "put", "hit", "cut", "set", "read",
}


def load(name: str) -> dict:
    return json.loads((ROOT / PACKS[name][0]).read_text(encoding="utf-8"))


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


@pytest.mark.parametrize("name", list(PACKS))
def test_shape(name):
    p = load(name)
    assert len(p["points"]) == 1
    assert [lv["kind"] for lv in p["levels"]] == ["teach", "drill", "drill", "apply", "boss"]
    assert sum(len(lv["item_ids"]) for lv in p["levels"]) == 28
    assert len(p["points"][0]["teach_cards"]) == 3
    prefix = PACKS[name][1]
    assert all(it["id"].startswith(prefix) for it in p["items"])


@pytest.mark.parametrize("name", list(PACKS))
def test_grading_all_correct(name):
    for item in load(name)["items"]:
        result = grade_item(item, _response(item))
        assert result["correct"], f"{item['id']} 标准答案判错：{result}"


@pytest.mark.parametrize("name", list(PACKS))
def test_wrong_choices_rejected(name):
    for item in load(name)["items"]:
        if item["type"] != "choice":
            continue
        for opt in item["payload"]["options"]:
            if opt["id"] not in item["payload"]["correct_option_ids"]:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_pres_progressive_be_plus_ing():
    bad = re.compile(r"\b(is|are|am)\s+(play|read|run|swim|make|write|knock|watch|study|sleep|come)\b", re.I)
    for iid, text in correct_texts(load("pres_progressive")):
        assert not bad.search(text), f"{iid}: be 后面跟了原形 → {text}"
        assert not re.search(r"\bis\s+plays\b", text, re.I), f"{iid}: be + -s → {text}"


def test_future_no_double_marking():
    bad = re.compile(r"\bwill\s+(goes|comes|rains|falls|has|is)\b", re.I)
    for iid, text in correct_texts(load("future_simple")):
        assert not bad.search(text), f"{iid}: will 后不是原形 → {text}"
        assert "will to " not in text.lower(), f"{iid}: will 后加了 to → {text}"
        assert not re.search(r"\b(if|when|as soon as)\b[^,]*\bwill\b", text, re.I), \
            f"{iid}: 从句用了 will（应主将从现） → {text}"


def test_past_progressive_was_were():
    bad = re.compile(r"\b(was|were)\s+(do|play|read|watch|sleep|talk|cook|drive|walk)\b", re.I)
    for iid, text in correct_texts(load("past_progressive")):
        assert not bad.search(text), f"{iid}: was/were 后跟了原形 → {text}"
        assert not re.search(r"\b(they|we|you|students|children)\s+was\b", text, re.I), \
            f"{iid}: 复数主语用了 was → {text}"


def test_past_perfect_uses_participle():
    for iid, text in correct_texts(load("past_perfect")):
        for m in re.finditer(r"\bhad\s+(\w+)", text, re.I):
            word = m.group(1).lower()
            if word in {"already", "never", "just"}:
                continue
            assert word in PAST_PARTICIPLES, f"{iid}: had 后不是过去分词 → {text}"


def test_perf_progressive_been_plus_ing():
    bad = re.compile(
        r"\b(have|has)\s+been\s+(learn|wait|work|live|rain|read|write|prepare|know|study|snow)\b", re.I)
    for iid, text in correct_texts(load("perf_progressive")):
        assert not bad.search(text), f"{iid}: been 后面跟了原形 → {text}"
        assert not re.search(r"\bhave been knowing\b", text, re.I), \
            f"{iid}: 状态动词 know 用了完成进行时 → {text}"


def test_tense_unit_has_all_eight_points():
    live = json.loads((ROOT / "pack.live.json").read_text(encoding="utf-8"))
    unit = next(u for u in live["units"] if u["id"] == "U-TENSE")
    assert unit["point_ids"] == [
        "G-PRES-SIMPLE", "G-PRES-PROGRESSIVE", "G-PAST-SIMPLE", "G-FUTURE-SIMPLE",
        "G-PAST-PROGRESSIVE", "G-PRES-PERFECT", "G-PAST-PERFECT", "G-PERF-PROGRESSIVE",
    ]
    for pid in unit["point_ids"]:
        point = next(p for p in live["points"] if p["id"] == pid)
        assert point["level_ids"], f"{pid} 没有关卡"
