"""守住「AI 出题 → 结构化」这条链路的不变量。

跑法（仓库根）：
    services/api/.venv/bin/python -m pytest services/api/tests/test_normalize_grammar_items.py -q
或没有 venv 时：
    python3 -m pytest services/api/tests/test_normalize_grammar_items.py -q
"""
from __future__ import annotations

import importlib.util
import json
import subprocess
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[3]          # services/api/tests → repo
TOOLS = REPO / "tools"
PACK = REPO / "services" / "api" / "data" / "grammar_level" / "pack.past_perfect.json"
RAW = REPO / "tools" / "fixtures" / "raw.past_perfect.json"


def _load(name: str):
    path = TOOLS / f"{name}.py"
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@pytest.fixture(scope="module")
def built(tmp_path_factory):
    out = tmp_path_factory.mktemp("ai") / "pack.ai.json"
    proc = subprocess.run(
        [sys.executable, str(TOOLS / "normalize_grammar_items.py"),
         "--raw", str(RAW), "--pack", str(PACK), "--repo", str(REPO), "--out", str(out)],
        capture_output=True, text=True,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    return json.loads(out.read_text(encoding="utf-8")), out


def test_only_clean_items_survive(built):
    pack, _ = built
    ai = [it for it in pack["items"] if it["id"].startswith("IT-PD-AI")]
    assert ai, "一条都没入库，说明闸门把好题也拦了"
    g = _load("normalize_grammar_items").Grade(REPO)
    for item in ai:
        assert g.grade_item(item, _load("normalize_grammar_items").reference_response(item))["correct"]
        neg = _load("normalize_grammar_items").negative_response(item)
        if neg is not None:
            assert not g.grade_item(item, neg)["correct"], f"{item['id']} 无区分度"


def test_ids_and_level_wiring(built):
    pack, _ = built
    ids = [it["id"] for it in pack["items"]]
    assert len(ids) == len(set(ids))
    level = next(lv for lv in pack["levels"] if lv["id"].endswith("-AI"))
    point = next(p for p in pack["points"] if p["id"] == "G-PAST-PERFECT")
    assert level["id"] in point["level_ids"]
    assert level["item_ids"] and all(i.startswith("IT-PD-AI") for i in level["item_ids"])
    assert level["kind"] == "drill"


def test_error_span_points_at_the_error(built):
    pack, _ = built
    for it in pack["items"]:
        if not it["id"].startswith("IT-PD-AI") or it["type"] != "error_fix":
            continue
        s, e = it["payload"]["error_span"]
        assert 0 <= s < e <= len(it["payload"]["sentence"])
        assert it["payload"]["sentence"][s:e].lower() != it["payload"]["correct"].lower()


def test_pack_passes_validator(built):
    pytest.importorskip("jsonschema", reason="validator 依赖 jsonschema，接口 venv 未装")
    _, out = built
    proc = subprocess.run([sys.executable, str(TOOLS / "validate_grammar_pack.py"), str(out)],
                          capture_output=True, text=True)
    assert proc.returncode == 0, proc.stdout
    assert "error=0" in proc.stdout and "warning=0" in proc.stdout
