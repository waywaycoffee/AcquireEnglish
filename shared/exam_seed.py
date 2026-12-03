"""题型库种子数据：抽题、考点覆盖、试卷组题。

数据：shared/data/seeds/exam_questions.seed.jsonl
正式库仍以 docs/sql/question_bank.sql 为准，这里保证在没有 MySQL 时也能跑通
「读完一篇 → 按考点抽 3~5 题」的链路。
"""

from __future__ import annotations

import random
from functools import lru_cache
from typing import Any, Iterable, Sequence

from corpus_seed import load_seed

DIFFICULTY_MIX = (3, 4, 3)  # 简单:中等:难


@lru_cache(maxsize=1)
def load_questions() -> tuple[dict[str, Any], ...]:
    return tuple(dict(row) for row in load_seed('exam_questions'))


def _passage_index() -> dict[str, str]:
    index: dict[str, str] = {}
    for row in load_questions():
        group = str(row.get('stem_group') or '')
        passage = str(row.get('passage') or '')
        if group and passage and group not in index:
            index[group] = passage
    return index


def attach_passage(question: dict[str, Any]) -> dict[str, Any]:
    """同组题目共享原文：抽到小题时补上组内 passage。"""
    group = str(question.get('stem_group') or '')
    if group and not question.get('passage'):
        question = dict(question)
        question['passage'] = _passage_index().get(group, '')
    return question


def coverage() -> dict[str, int]:
    counts: dict[str, int] = {}
    for row in load_questions():
        point = str(row.get('point_id') or 'unknown')
        counts[point] = counts.get(point, 0) + 1
    return counts


def point_gaps(min_per_point: int = 5) -> dict[str, int]:
    return {point: count for point, count in coverage().items() if count < min_per_point}


def _matches(row: dict[str, Any], point_id: str | None, exam: str | None,
             cefr: str | None, q_type: str | None) -> bool:
    if point_id and row.get('point_id') != point_id:
        return False
    if exam and exam not in (row.get('exam_tags') or []):
        return False
    if cefr and row.get('cefr_level') != cefr:
        return False
    if q_type and row.get('q_type') != q_type:
        return False
    return True


def pick_questions(
    point_id: str | None = None,
    exam: str | None = None,
    cefr: str | None = None,
    q_type: str | None = None,
    count: int = 5,
    exclude_q_ids: Iterable[int] | None = None,
    difficulty_mix: Sequence[int] = DIFFICULTY_MIX,
    seed: int | None = None,
) -> dict[str, Any]:
    """按考点抽题；返回 {items, requested, returned, gap}。"""
    exclude = {int(x) for x in (exclude_q_ids or [])}
    pool = [
        dict(row) for row in load_questions()
        if int(row.get('q_no') or 0) not in exclude
        and _matches(row, point_id, exam, cefr, q_type)
    ]
    rng = random.Random(seed)

    if not pool:
        return {'items': [], 'requested': count, 'returned': 0,
                'gap': count, 'point_id': point_id}

    picked: list[dict[str, Any]] = []
    seen_stems: set[str] = set()
    # 按难度配比取题：3 简单 / 4 中等 / 3 难，取不满就降级到全池
    for difficulty, quota in zip((1, 2, 3), difficulty_mix):
        bucket = [row for row in pool if int(row.get('difficulty') or 2) == difficulty]
        rng.shuffle(bucket)
        for row in bucket:
            if len(picked) >= count:
                break
            if row['stem'] in seen_stems:
                continue
            picked.append(row)
            seen_stems.add(row['stem'])
        if len(picked) >= count:
            break

    if len(picked) < count:
        rest = [row for row in pool if row['stem'] not in seen_stems]
        rng.shuffle(rest)
        picked.extend(rest[:count - len(picked)])

    items = [attach_passage(row) for row in picked]
    return {
        'items': items,
        'requested': count,
        'returned': len(items),
        'gap': max(0, count - len(items)),
        'point_id': point_id,
    }


def group_by_passage(items: Sequence[dict[str, Any]]) -> list[dict[str, Any]]:
    """同一共享题干的题合并成一题组，便于前端一次展示。"""
    groups: dict[str, list[dict[str, Any]]] = {}
    order: list[str] = []
    for item in items:
        key = str(item.get('stem_group') or f"q{item.get('q_no')}")
        if key not in groups:
            groups[key] = []
            order.append(key)
        groups[key].append(item)
    out = []
    for key in order:
        rows = groups[key]
        out.append({
            'group': key,
            'passage': next((r.get('passage') for r in rows if r.get('passage')), ''),
            'questions': rows,
        })
    return out
