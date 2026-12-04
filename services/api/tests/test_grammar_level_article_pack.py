"""冠词题包的回归测试。

冠词题最怕两件事：a/an 按字母而不是按音素出题；改错题的 error_span 切到了单词内部的字母。
前者用显式白名单校验（hour/honest/umbrella 必须 an，university/useful 必须 a），
后者按切片核对错处文本。
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402


def _find_pack() -> Path:
    root = Path(__file__).resolve().parents[3]
    candidates = [
        os.environ.get("ARTICLE_PACK_PATH"),
        root / "pack.article.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.article.json",
    ]
    for c in candidates:
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 article pack，检查安装路径")


PACK_PATH = _find_pack()


@pytest.fixture(scope="module")
def pack() -> dict:
    return json.loads(PACK_PATH.read_text(encoding="utf-8"))


def _response(item: dict) -> object:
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


def test_shape(pack: dict) -> None:
    assert len(pack["items"]) == 28
    assert len({i["id"] for i in pack["items"]}) == 28
    assert len(pack["levels"]) == 5
    assigned = [iid for lv in pack["levels"] for iid in lv["item_ids"]]
    assert len(assigned) == 28
    assert set(assigned) == {i["id"] for i in pack["items"]}
    assert len(pack["points"][0]["teach_cards"]) == 3


def test_every_key_grades_correct(pack: dict) -> None:
    for item in pack["items"]:
        result = grade_item(item, _response(item))
        assert result["correct"], f"{item['id']} 标准答案判错：{result}"


def test_wrong_answers_are_rejected(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] != "choice":
            continue
        correct = item["payload"]["correct_option_ids"]
        for opt in item["payload"]["options"]:
            if opt["id"] not in correct:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_error_spans_slice_exact_wrong_phrase(pack: dict) -> None:
    expected = {
        "IT-ART-09": "a",
        "IT-ART-10": "the school",
        "IT-ART-11": "the football",
        "IT-ART-12": "a",
        "IT-ART-13": "a",
        "IT-ART-26": "a",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]
        assert p["sentence"][a:b] != p["correct"]


def test_a_an_uses_sound_not_letter(pack: dict) -> None:
    """固定搭配清单：这些词前面必须是 an，这几个必须是 a。"""
    must_an = {"hour", "honest", "umbrella", "engineer", "English", "apple", "orange", "MBA"}
    must_a = {"university", "useful", "doctor", "nurse", "book", "European"}

    def correct_text(item: dict) -> str:
        p, t = item["payload"], item["type"]
        if t == "choice":
            right = [o["text"] for o in p["options"]
                     if o["id"] in p["correct_option_ids"]][0]
            return p.get("sentence", "").replace("___", right)
        if t == "fill_blank":
            text = p["template"]
            for b in p["blanks"]:
                text = text.replace("{{" + b["id"] + "}}", b["answer"])
            return text
        if t == "error_fix":
            a, b = p["error_span"]
            return p["sentence"][:a] + p["correct"] + p["sentence"][b:]
        if t == "sentence_build":
            toks = {x["id"]: x["text"] for x in p["tokens"]}
            return " ".join(toks[i] for i in p["answers"][0])
        return p["answers"][0]

    def article_of(sentence: str, word: str) -> str | None:
        for art in ("an", "a"):
            if f"{art} {word}." in sentence or f"{art} {word} " in sentence:
                return art
        return None

    for item in pack["items"]:
        text = correct_text(item).lower()
        for w in must_an:
            art = article_of(text, w.lower())
            if art:
                assert art == "an", f"{item['id']}: {w} 前应为 an"
        for w in must_a:
            art = article_of(text, w.lower())
            if art:
                assert art == "a", f"{item['id']}: {w} 前应为 a"
