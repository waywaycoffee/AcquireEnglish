"""门禁回归测试：tools/video/search_watch_categories.py + agent_reach_candidates.py.

这些用例来自 2026-12-19 的 20 条 B 站英文查询实测（见 tools/video/AGENT_REACH_BENCH.md）：
- “游戏OST原声合集”因为 \\bOST\\b 在 CJK 邻接时不成立漏进过；
- “【中配】…”“【中文语音】…”中文配音漏进过；
- “全流程 / 实况”被 LECTURE 当成讲解课误杀。
"""

from __future__ import annotations

import importlib.util
from pathlib import Path

_REPO = Path(__file__).resolve().parents[3]


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


gate = _load("swc_gate", _REPO / "tools" / "video" / "search_watch_categories.py")
ar_import = _load("ar_import", _REPO / "tools" / "video" / "agent_reach_candidates.py")


def test_ost_adjacent_to_cjk_not_full_english():
    assert gate._full_english("空洞骑士/Hollow Knight 游戏OST原声合集") is False
    assert gate._full_english("Hollow Knight OST collection") is False


def test_chinese_dub_rejected():
    assert gate._full_english("【41集全·中文语音】计算机科学速成课") is False
    assert gate._full_english("【中配】AI Infrastructure Explained") is False
    assert gate._kind("科技", "【中配】AI Infrastructure Explained", "EdgeAITech") == ""


def test_game_gameplay_walkthrough_passes_game_category():
    assert gate._kind("游戏", "空洞骑士/Hollow Knight 英文版全流程", "沉默Mute") == "generic"
    assert gate._kind("游戏", "【空洞骑士/Hollow Knight】完整流程（实况）更新中", "4444___") == "generic"


def test_gameplay_exemption_is_game_only():
    # 非游戏类不走玩法放行，仍然按讲解课拒绝
    assert gate._kind("科技", "Crash Course 全流程 英文版", "x") == ""


def test_chinese_game_walkthrough_still_rejected():
    assert gate._kind("游戏", "【星露谷物语】超详细新手入坑攻略", "良小明") == ""


def test_game_livestream_replay_rejected():
    assert gate._kind("游戏", "【けい】Hollow Knight 空洞骑士【直播回放】", "TickTackMeow") == ""
    assert gate._kind("游戏", "[bluesr/录播] 2026-12-12|FIRST SEA OF SORROW SPEEDRUNS", "x") == ""


def test_agent_reach_import_applies_gate_and_drops_missing_bvid():
    payload = {
        "category": "游戏",
        "keyword": "Hollow Knight English",
        "items": [
            {
                "title": "【けい】Hollow Knight 空洞骑士【直播回放】",
                "author": "TickTackMeow",
                "raw": {"bvid": "BV1aa411c7mD", "duration": "3:49:33", "play": 10},
            },
            {
                "title": "Hollow Knight English Playthrough Part 1",
                "author": "Teacher",
                "raw": {"bvid": "BV1bb411c7mD", "duration": "25:31", "play": "1.2万"},
            },
            {
                "title": "Hollow Knight English Guide",
                "author": "NoBvid",
                "raw": {"bvid": "", "duration": "10:00", "play": 5},
            },
        ],
    }
    rows = ar_import.rows_from_payload(payload, category="游戏", gate=gate)
    assert [r["bvid"] for r in rows] == ["BV1bb411c7mD"]
    assert rows[0]["duration_sec"] == 25 * 60 + 31
    assert rows[0]["play"] == 12000
    assert rows[0]["pick"]