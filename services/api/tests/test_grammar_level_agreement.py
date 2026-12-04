"""主谓一致规则的行为约束。跑法：python3 -m pytest tests/test_agreement.py"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.agreement import check, merged_issues  # noqa: E402
from grammar_level.lint import lint_sentence  # noqa: E402

FLAGGED = [
    ("He go to school every day.", "goes"),
    ("She usually go to bed at ten.", "goes"),
    ("My brother don't watch TV on weekdays.", "doesn't"),
    ("My mother get up at six.", "gets"),
    ("Lily take the bus at 7:30.", "takes"),
    ("Tom and his brother goes to school.", "go"),
    ("They goes home.", "go"),
    ("I goes home.", "go"),
    ("The students is happy.", "are"),
    ("The children plays here.", "play"),
    ("Everyone know the answer.", "knows"),
    ("She have a book.", "has"),
]

CLEAN = [
    "He goes to school by bike.",
    "My father works in a hospital.",
    "Does he go to school?",
    "He can go home.",
    "I want to go home.",
    "The answer is right.",
    "Tom and his brother go to school.",
    "My parents work here.",
    "She doesn't like coffee.",
]


def test_flagged_cases():
    for sentence, suggestion in FLAGGED:
        issues = check(sentence)
        assert issues, f"应报未报：{sentence}"
        assert suggestion in issues[0]["suggestions"], f"{sentence} 应建议 {suggestion}，实际 {issues}"


def test_no_false_positive():
    for sentence in CLEAN:
        assert check(sentence) == [], f"误报：{sentence} → {check(sentence)}"


def test_span_points_at_verb():
    issues = check("He go to school every day.")
    sentence = "He go to school every day."
    assert sentence[issues[0]["start"]:issues[0]["end"]] == "go"


def test_merge_dedup_same_span():
    external = [{"start": 3, "end": 5, "kind": "Agreement", "message": "harper",
                 "suggestions": ["goes"], "source": "harper"}]
    merged = merged_issues("He go to school.", external)
    assert len([i for i in merged if (i["start"], i["end"]) == (3, 5)]) == 1


def test_lint_without_harper_is_local_only():
    out = lint_sentence("My mother get up at six.", use_harper=False)
    assert out["harper"] is False
    assert out["issues"] and out["issues"][0]["source"] == "local-agreement"
