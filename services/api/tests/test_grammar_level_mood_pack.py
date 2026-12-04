"""虚拟语气题包回归。

五条固定不变量（后续改题退化会直接红）：
1. if 虚拟里 be 不许出现 was（I / he / she / it 一律 were）；
2. 两边时态必须配套：从句 had done → 主句 would have done；从句过去式 → 主句 would do；
3. wish 从句不许用现在时原形（wish I can / wish I have 视为错误）；
4. 省略 if 的倒装只能由 Were / Had / Should 开头，且不能同时保留 If；
5. 每道选择题的干扰项都必须判错。
"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import grade_item  # noqa: E402


def _find_pack() -> Path:
    root = Path(__file__).resolve().parents[3]
    for c in (
        os.environ.get("MOOD_PACK_PATH"),
        root / "pack.mood.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.mood.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 mood pack，检查安装路径")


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


def _correct_text(item: dict) -> str:
    p, t = item["payload"], item["type"]
    if t == "choice":
        right = [o["text"] for o in p["options"] if o["id"] in p["correct_option_ids"]][0]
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


def _all_correct_texts(pack: dict) -> list[tuple[str, str]]:
    out: list[tuple[str, str]] = []
    for item in pack["items"]:
        if item["type"] in ("transform", "translate"):
            for ans in item["payload"]["answers"]:
                out.append((item["id"], ans))
        else:
            out.append((item["id"], _correct_text(item)))
    return out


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


def test_wrong_choices_rejected(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] != "choice":
            continue
        for opt in item["payload"]["options"]:
            if opt["id"] not in item["payload"]["correct_option_ids"]:
                assert not grade_item(item, [opt["id"]])["correct"], item["id"]


def test_error_spans(pack: dict) -> None:
    expected = {
        "IT-MD-09": "was",
        "IT-MD-10": "studied",
        "IT-MD-11": "will rain",
        "IT-MD-12": "can",
        "IT-MD-13": "went",
        "IT-MD-24": "have",
        "IT-MD-28": "would passed",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def test_no_was_in_if_clause(pack: dict) -> None:
    pattern = re.compile(r"\bif\s+(i|he|she|it)\s+was\b", re.IGNORECASE)
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: if 虚拟里用了 was → {text}"


# 只认「had + 过去分词」：had enough time 里的 had 是实义动词，不算虚拟助动词。
# 规则分词 -ed / -en，加不规则动词小表。
_IRREGULAR = (
    "left|taken|come|seen|done|been|got|gotten|gone|known|read|made|bought|told|"
    "caught|lost|found|built|sent|spent|kept|met|paid|said|heard|felt|held|stood|"
    "understood|written|spoken|broken|chosen|driven|eaten|given|forgotten|hidden"
)
_HAD_DONE = re.compile(
    r"\bif\b[^,]*?\bhad\s+(?:\w+ed|\w+en|" + _IRREGULAR + r")\b",
    re.IGNORECASE,
)


def test_tense_pairing(pack: dict) -> None:
    for iid, text in _all_correct_texts(pack):
        low = text.lower()
        if _HAD_DONE.search(low):
            assert re.search(r"would(n't)? have|could have|might have", low), \
                f"{iid}: 从句 had done 但主句没配 would have → {text}"
        if re.search(r"\bwould have\b|wouldn't have\b", low) and "if " in low:
            assert _HAD_DONE.search(low), \
                f"{iid}: 主句 would have done 但从句不是 had done → {text}"


def test_wish_clause_tense(pack: dict) -> None:
    pattern = re.compile(r"\bwish\b[^.]*\b(can|have|is|am|are|will)\b", re.IGNORECASE)
    for iid, text in _all_correct_texts(pack):
        assert not pattern.search(text), f"{iid}: wish 从句用了现在时原形 → {text}"
    texts = " ".join(t for _, t in _all_correct_texts(pack))
    assert "wish I were" in texts
    assert "wish I had" in texts


def test_inversion(pack: dict) -> None:
    texts = " ".join(t for _, t in _all_correct_texts(pack))
    assert re.search(r"(^|[.!?]\s)Were I you", texts), "缺少 Were I you 倒装"
    assert re.search(r"(^|[.!?]\s)Had he", texts), "缺少 Had he 倒装"
    assert not re.search(r"\bIf\b[^.]*\bHad\b", texts), "倒装后又保留了 If"
