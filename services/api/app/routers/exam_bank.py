"""题型库查询：按考点抽题、考点覆盖。

数据源：shared/data/seeds/exam_questions.seed.jsonl（与 ik_question 同构）。
数据库就绪后，service 内部换成 SQL 查询即可，接口不变。
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Query


def _shared_dir() -> Path:
    for base in Path(__file__).resolve().parents:
        candidate = base / 'shared' / 'exam_seed.py'
        if candidate.is_file():
            return base / 'shared'
    return Path(__file__).resolve().parents[4] / 'shared'


_SHARED = _shared_dir()
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

from exam_seed import coverage, group_by_passage, pick_questions, point_gaps  # noqa: E402

router = APIRouter(prefix="/exam/questions", tags=["exam-questions"])


@router.get("/pick")
def pick(
    point_id: Annotated[str | None, Query(max_length=64)] = None,
    exam: Annotated[str | None, Query(max_length=16)] = None,
    cefr: Annotated[str | None, Query(max_length=8)] = None,
    q_type: Annotated[str | None, Query(max_length=16)] = None,
    count: Annotated[int, Query(ge=1, le=10)] = 5,
    exclude: Annotated[str | None, Query(max_length=200, description='逗号分隔的题号')] = None,
) -> dict:
    excludes = []
    if exclude:
        for token in exclude.split(','):
            token = token.strip()
            if token.isdigit():
                excludes.append(int(token))
    result = pick_questions(
        point_id=point_id, exam=exam, cefr=cefr, q_type=q_type,
        count=count, exclude_q_ids=excludes,
    )
    result['ok'] = True
    result['groups'] = group_by_passage(result['items'])
    return result


@router.get("/coverage")
def question_coverage(min_per_point: Annotated[int, Query(ge=1, le=50)] = 5) -> dict:
    return {
        'ok': True,
        'counts': coverage(),
        'gaps': point_gaps(min_per_point),
        'min_per_point': min_per_point,
    }
