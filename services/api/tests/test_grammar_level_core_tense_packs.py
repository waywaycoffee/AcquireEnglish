"""三个基础时态包（一般现在 / 一般过去 / 现在完成）的回归测试。

这三个点最早只有 4 关 8 题的骨架版，补齐到 5 关 28 题后，
除了通用结构检查，再各钉一组“最容易写错”的反例检查。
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
    "pres_simple": ("pack.pres_simple.json", "IT-PS-"),
    "past_simple": ("pack.past_simple.json", "IT-PA-"),
    "pres_perfect": ("pack.pres_perfect.json", "IT-PC-"),
}

PAST_PARTICIPLES = {
    "gone", "seen", "eaten", "written", "done", "been", "taken", "bought", "lived",
    "finished", "known", "read", "had", "lost", "learned", "learnt", "taught",
    "fallen", "come", "met", "made", "worked", "started", "played", "sold", "kept",
    "forgotten", "given", "sent", "got", "gotten", "found", "grown", "heard",
}

THIRD_PERSON_SUBJECTS = re.compile(
    r"\b(he|she|it|my father|my mother|my sister|my brother|the sun|water|the earth)\b", re.I)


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
        assert grade_item(item, _response(item))["correct"], item["id"]


@pytest.mark.parametrize("name", list(PACKS))
def test_wrong_choices_rejected(name):
    for item in load(name)["items"]:
        if item["type"] != "choice":
            continue
        for opt in item["payload"]["options"]:
            if opt["id"] not in item["payload"]["correct_option_ids"]:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_pres_simple_no_bare_base_verb_after_third_person():
    subject = r"(he|she|it|my sister|my father|my mother|my brother)"
    base = r"(go|play|like|live|watch|study|read|want|have|boil|rise)"
    pattern = re.compile(rf"\b{subject}\s+{base}\b", re.I)
    for iid, text in correct_texts(load("pres_simple")):
        for m in pattern.finditer(text):
            prefix = text[:m.start()].strip().lower()
            # 「Does she like …?」「Doesn't he go …?」是正确用法，借了 do 就该用原形
            if re.search(r"\b(does|doesn't|do|don't)$", prefix):
                continue
            raise AssertionError(f"{iid}: 三单主语后用了原形 → {text}")


def test_past_simple_did_takes_base_verb():
    for iid, text in correct_texts(load("past_simple")):
        assert not re.search(r"\b(did|didn't)\s+(went|saw|had|ate|bought|came|got|made|was|were)\b",
                             text, re.I), f"{iid}: did 后用过去式 → {text}"
        assert not re.search(r"\b(they|we|you)\s+was\b", text, re.I), f"{iid}: 复数配 was → {text}"
        assert not re.search(r"\b(he|she|it)\s+were\b", text, re.I), f"{iid}: 单数配 were → {text}"
        assert "goed" not in text.lower() and "buyed" not in text.lower(), f"{iid}: {text}"


def test_pres_perfect_uses_participle_and_no_past_marker():
    bad_marker = re.compile(r"\b(yesterday|last night|last week|last year|two days ago|just now)\b", re.I)
    for iid, text in correct_texts(load("pres_perfect")):
        for m in re.finditer(r"\b(have|has|haven't|hasn't)\s+(\w+)", text, re.I):
            word = m.group(2).lower()
            # 疑问倒装时 have 后面紧跟主语，判分词没有意义
            if word in {"been", "already", "never", "ever", "not",
                        "i", "you", "we", "they", "he", "she", "it"}:
                continue
            assert word in PAST_PARTICIPLES, f"{iid}: have/has 后不是过去分词 → {text}"
        # 反例题（把 have seen 改成 saw）本来就该是过去时，跳过
        if not re.search(r"\b(have|has)\b", text, re.I):
            continue
        assert not bad_marker.search(text), f"{iid}: 现在完成时混用明确过去时间 → {text}"
        assert "have went" not in text.lower(), f"{iid}: {text}"


BASELINE_KINDS = ["teach", "drill", "drill", "apply", "boss"]
BASELINE_ITEMS = 28
EXTRA_KINDS = {"drill", "apply", "boss"}


def test_live_every_point_is_full():
    """每点至少 5 关 / 28 题 / 3 张讲解卡；允许在后面追加 AI 补充关。

    追加关不改变基线五关的顺序与题量，只是多出来的练习，所以这里做
    「基线满足 + 追加关合法」的下界校验，不再锁死每点恰好 5 关 28 题。
    """
    live = json.loads((ROOT / "pack.live.json").read_text(encoding="utf-8"))
    level_items = {lv["id"]: len(lv["item_ids"]) for lv in live["levels"]}
    kinds = {lv["id"]: lv["kind"] for lv in live["levels"]}
    orders = {lv["id"]: lv["order"] for lv in live["levels"]}
    for point in live["points"]:
        lids = point["level_ids"]
        assert len(lids) >= 5, f"{point['id']} 关卡数 {len(lids)}"
        assert [kinds[i] for i in lids[:5]] == BASELINE_KINDS, point["id"]
        assert sum(level_items[i] for i in lids[:5]) >= BASELINE_ITEMS, point["id"]
        for extra in lids[5:]:
            assert kinds[extra] in EXTRA_KINDS, f"{point['id']} 追加关 {extra} 类型不合法"
            assert level_items[extra] > 0, f"{point['id']} 追加关 {extra} 没有题目"
            # 追加关必须排在基线之后，避免打乱闯关顺序
            assert orders[extra] > max(orders[i] for i in lids[:5]), point["id"]
        assert len(point["teach_cards"]) >= 3, point["id"]
