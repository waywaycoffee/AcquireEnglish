"""LanguageTool 接入的行为约束：映射、缓存、降级。不依赖真实 LT 服务。"""
from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level import writing  # noqa: E402

FAKE = {
    "matches": [
        {
            "message": "Use “an” instead of ‘a’ if the following word starts with a vowel sound.",
            "shortMessage": "Wrong article",
            "offset": 8,
            "length": 1,
            "replacements": [{"value": "an"}, {"value": "the"}],
            "rule": {"id": "EN_A_VS_AN", "description": "Use of article",
                     "category": {"id": "GRAMMAR", "name": "Grammar"}},
        },
        {
            "message": "Possible typo",
            "offset": 30,
            "length": 5,
            "replacements": [],
            "rule": {"id": "MORFOLOGIK_RULE_EN_US", "category": {"id": "TYPOS"}},
        },
    ]
}


def test_mapping_and_cache(monkeypatch):
    calls = {"n": 0}

    def fake_post(text, language):
        calls["n"] += 1
        return FAKE

    monkeypatch.setattr(writing, "_post_check", fake_post)
    writing._CACHE.clear()

    out = writing.correct("He is a apple and a orang.")
    assert out["count"] == 2 and not out["degraded"]
    assert out["matches"][0]["zh_hint"].startswith("冠词")
    assert out["matches"][0]["replacements"][0] == "an"
    assert out["matches"][0]["text"] == "a"

    # 第二次同文命中缓存，不再打 LanguageTool
    writing.correct("He is a apple and a orang.")
    assert calls["n"] == 1


def test_degrade_when_service_down(monkeypatch):
    def boom(text, language):
        raise OSError("connection refused")

    monkeypatch.setattr(writing, "_post_check", boom)
    writing._CACHE.clear()
    out = writing.correct("Some long essay text.")
    assert out["degraded"] is True
    assert out["matches"] == []


def test_too_long_raises(monkeypatch):
    with pytest.raises(ValueError):
        writing.correct("x" * (writing.MAX_CHARS + 1))


def test_summary_by_sentence():
    out = writing.summary_by_sentence({"matches": [
        {"offset": 1, "zh_hint": "冠词", "message": "a"},
        {"offset": 1, "zh_hint": "拼写", "message": "b"},
    ]})
    assert out[0]["count"] == 2 and len(out[0]["hints"]) == 2
