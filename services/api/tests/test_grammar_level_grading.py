"""判题规则的行为约束。不装 pytest 也能跑：python3 tests/test_grading.py"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from grammar_level.grading import (  # noqa: E402
    grade_item, normalize, similarity,
)


def test_normalize_contraction_and_case():
    assert normalize("Do NOT like") == normalize("don't like")
    assert normalize("He does not go.") == normalize("He doesn't go")
    assert normalize("at six") == normalize("at 6")


def test_choice():
    item = {"type": "choice", "payload": {"options": [{"id": "A", "text": "work"}, {"id": "B", "text": "works"}],
                                          "correct_option_ids": ["B"]}}
    assert grade_item(item, "B")["correct"]
    assert grade_item(item, ["B"])["correct"]
    assert not grade_item(item, "A")["correct"]


def test_fill_blank_accepts_alternate_form():
    item = {"type": "fill_blank", "payload": {"template": "They {{b1}} coffee.",
                                              "blanks": [{"id": "b1", "answer": "don't like", "accept": ["do not like"]}]}}
    assert grade_item(item, {"b1": "do not like"})["correct"]
    assert grade_item(item, {"b1": "DON'T LIKE"})["correct"]
    assert not grade_item(item, {"b1": "doesn't like"})["correct"]


def test_sentence_build_order_and_text_fallback():
    payload = {"tokens": [{"id": "t1", "text": "She"}, {"id": "t2", "text": "usually"},
                          {"id": "t3", "text": "goes"}],
               "answers": [["t1", "t2", "t3"]]}
    item = {"type": "sentence_build", "payload": payload}
    assert grade_item(item, ["t1", "t2", "t3"])["correct"]
    assert grade_item(item, ["She", "usually", "goes"])["correct"]
    assert not grade_item(item, ["t2", "t1", "t3"])["correct"]


def test_error_fix_requires_right_span():
    item = {"type": "error_fix", "payload": {"sentence": "My brother don't watch TV.",
                                             "error_span": [11, 16], "correct": "doesn't"}}
    assert grade_item(item, {"span": [11, 16], "replacement": "doesn't"})["correct"]
    # 形式对、位置错 → 不算对（说明没定位到错因）
    assert not grade_item(item, {"span": [3, 10], "replacement": "doesn't"})["correct"]
    assert not grade_item(item, {"span": [11, 16], "replacement": "don't"})["correct"]


def test_error_fix_lint_assist_for_messy_spelling():
    item = {"type": "error_fix", "payload": {"sentence": "My brother don't watch TV.",
                                             "error_span": [11, 16], "correct": "doesn't"}}
    lints = [{"start": 11, "end": 16, "kind": "Agreement", "message": "x",
              "suggestions": ["doesn't"], "source": "harper"}]
    # 漏写撇号：纯字符串比对判错，但语法检查器确认改法正确
    assert grade_item(item, {"span": [11, 16], "replacement": "doesnt"}, lints)["correct"]
    # 没有 lint 依据时不放行
    assert not grade_item(item, {"span": [11, 16], "replacement": "doesnt"})["correct"]


def test_transform_tolerates_punctuation():
    item = {"type": "transform", "payload": {"source": "Tom plays.", "instruction": "改疑问",
                                             "answers": ["Does Tom play?"]}}
    assert grade_item(item, "does tom play")["correct"]


def test_translate_requires_target_structure():
    item = {"type": "translate", "payload": {"zh": "我妈妈六点起床。",
                                             "answers": ["My mother gets up at six."],
                                             "required_tokens": ["gets", "up"]}}
    assert grade_item(item, "My mother gets up at 6.")["correct"]
    got = grade_item(item, "My mother get up at six.")
    assert not got["correct"]
    # 缺目标结构时给出可执行的原因，而不是笼统的"答案错误"
    assert "gets" in got["reason"] or "get" in got["reason"]


def test_similarity_is_token_level():
    assert similarity("He go to school", "He goes to school") < 1.0
    assert similarity("He goes to school.", "he goes to school") == 1.0


if __name__ == "__main__":
    fails = 0
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print(f"PASS {name}")
            except AssertionError as exc:
                fails += 1
                print(f"FAIL {name}: {exc}")
    raise SystemExit(1 if fails else 0)
