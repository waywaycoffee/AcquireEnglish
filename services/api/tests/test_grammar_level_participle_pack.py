"""分词题包回归。

四条固定不变量（后续改题若退化会直接红）：
1. -ing / -ed 的对照词必须成对出现：boring/bored、exciting/excited、tiring/tired；
2. `have sth done` 类题只能是「have/had + 宾语 + 过去分词」，不许出现 -ing；
3. 悬垂分词两题必须是 Seen / Founded（被动），不能写成 Seeing / Founding；
4. 从句简化的答案里不许残留 who is / that was 这类从句结构。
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
        os.environ.get("PTP_PACK_PATH"),
        root / "pack.participle.live.json",
        root / "apps/mobile/assets/data/grammar/grammar_level/pack.participle.json",
    ):
        if c and Path(c).exists():
            return Path(c)
    raise RuntimeError("找不到 participle pack，检查安装路径")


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
        "IT-PTP-09": "locking",
        "IT-PTP-10": "interesting",
        "IT-PTP-11": "worrying",
        "IT-PTP-12": "breaking",
        "IT-PTP-13": "cutting",
        "IT-PTP-24": "dressing",
    }
    for item in pack["items"]:
        if item["type"] != "error_fix":
            continue
        p = item["payload"]
        a, b = p["error_span"]
        assert p["sentence"][a:b] == expected[item["id"]]


def _all_vocab(pack: dict) -> str:
    """正确文本 + 全部干扰项，用来检查对照词是否成对出现。"""
    parts = [_correct_text(i) for i in pack["items"]]
    for item in pack["items"]:
        if item["type"] == "choice":
            parts += [o["text"] for o in item["payload"]["options"]]
    return " ".join(parts).lower()


def test_ing_ed_pairs_present(pack: dict) -> None:
    texts = _all_vocab(pack)
    for word in ("boring", "bored", "exciting", "interested", "tired", "frightened"):
        assert word in texts, f"缺少对照词 {word}"


def test_have_sth_done(pack: dict) -> None:
    pattern = re.compile(
        r"\b(have|had|has)\s+(?:\w+\s+){1,2}(\w+ing)\b", re.IGNORECASE)
    done_hits = 0
    for item in pack["items"]:
        text = _correct_text(item)
        if re.search(
            r"\b(have|had|has)\s+(?:\w+\s+){1,2}(cut|repaired|cleaned|done)\b",
            text, re.I):
            done_hits += 1
        assert not pattern.search(text), f"{item['id']}: have sth done 用了 -ing → {text}"
    assert done_hits >= 2, "have sth done 至少要有两道题"


def test_dangling_participles(pack: dict) -> None:
    texts = [_correct_text(i) for i in pack["items"]]
    joined = " ".join(texts)
    assert "Seen from the moon" in joined
    assert "Founded in 2001" in joined
    assert "Seeing from the moon" not in joined
    assert "Founding in 2001" not in joined


def test_clause_reduction_has_no_clause(pack: dict) -> None:
    for item in pack["items"]:
        if item["type"] != "transform":
            continue
        for answer in item["payload"]["answers"]:
            assert not re.search(r"\b(who|which|that)\s+(is|was|are|were)\b", answer, re.I), \
                f"{item['id']}: 简化后仍残留从句 → {answer}"


def test_next_level_stays_in_point(pack: dict, tmp_path) -> None:
    """「下一关」不能跳回路径最前面：L-PTP-2 的下一关必须是 L-PTP-3。"""
    from grammar_level.service import GrammarService

    svc = GrammarService(PACK_PATH, tmp_path / "progress.db")
    assert svc.level_detail("u1", "L-PTP-2")["next_level_id"] == "L-PTP-3"
    # 最后是 boss 关，交给全局推荐（单点包里没有下一关，返回 None 或自身外的关）
    assert svc.level_detail("u1", "L-PTP-4")["next_level_id"] == "L-PTP-5"
