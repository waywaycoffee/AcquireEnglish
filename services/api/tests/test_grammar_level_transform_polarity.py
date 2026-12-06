"""句型转换的极性闸门：抄原句必须在否定/疑问变换上判错。

背景：`grade_transform` 原来只有相似度兜底，`He had finished.` 与
`He hadn't finished.` 相似度约 0.95，学生直接提交原句会被判对。
AI 出题批次里这类题被 negative test 抓出来，所以补一条极性/句式前置校验。
"""
from __future__ import annotations

from app.grammar_level.grading import grade_item


def _item(**payload):
    return {"id": "T", "point_id": "G-PAST-PERFECT", "type": "transform",
            "difficulty": 3, "stem": "按要求改写。", "payload": payload}


def test_negative_transform_rejects_source():
    item = _item(source="He had finished his lunch before noon.",
                 instruction="改为否定句",
                 answers=["He hadn't finished his lunch before noon."])
    assert grade_item(item, "He had finished his lunch before noon.")["correct"] is False
    assert grade_item(item, "He hadn't finished his lunch before noon.")["correct"] is True


def test_negative_transform_accepts_full_form():
    item = _item(source="They had left.", instruction="改为否定句",
                 answers=["They hadn't left."])
    assert grade_item(item, "They had not left.")["correct"] is True


def test_question_transform_rejects_statement():
    item = _item(source="He had finished his homework.", instruction="改为一般疑问句",
                 answers=["Had he finished his homework?"])
    assert grade_item(item, "He had finished his homework.")["correct"] is False
    assert grade_item(item, "Had he finished his homework?")["correct"] is True


def test_plain_transform_unaffected():
    item = _item(source="He left. Then I arrived.", instruction="用 when 合并",
                 answers=["When I arrived, he had left."])
    assert grade_item(item, "When I arrived, he had left.")["correct"] is True
    assert grade_item(item, "He left.")["correct"] is False
