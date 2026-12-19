"""语料库查询：物体句型、关联动词、胶水词模板。

数据先读 shared/data/seeds/*.jsonl（无 MySQL 也能跑），
表结构与 docs/sql/corpus.sql 一致，后续切库不改接口。
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Annotated

from fastapi import APIRouter, Query
from pydantic import BaseModel, Field

from app.services import corpus_retrieval


def _shared_dir() -> Path:
    for base in Path(__file__).resolve().parents:
        candidate = base / 'shared' / 'corpus_seed.py'
        if candidate.is_file():
            return base / 'shared'
    return Path(__file__).resolve().parents[4] / 'shared'


_SHARED = _shared_dir()
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

from corpus_seed import (  # noqa: E402
    glue_templates,
    grammar_points,
    related_verbs,
    sentences_for_object,
    stats,
)
from line_lesson import match_text  # noqa: E402

router = APIRouter(prefix="/learning/corpus", tags=["learning-corpus"])


@router.get("/stats")
def corpus_stats() -> dict:
    counts = stats()
    return {'ok': True, 'counts': counts, 'total': sum(counts.values())}


@router.get("/sentences")
def corpus_sentences(
    object: Annotated[str, Query(min_length=1, max_length=64)],
    scene: Annotated[str | None, Query(max_length=32)] = None,
    sentence_type: Annotated[str | None, Query(pattern="^(noun|action)$")] = None,
    exam: Annotated[str | None, Query(max_length=16)] = None,
    level: Annotated[str | None, Query(max_length=8)] = None,
    limit: Annotated[int, Query(ge=1, le=20)] = 6,
) -> dict:
    rows = sentences_for_object(
        object, scene=scene, sentence_type=sentence_type,
        exam=exam, level=level, limit=limit,
    )
    return {'ok': True, 'object': object, 'items': rows, 'missing': not rows}


@router.get("/object-verbs")
def corpus_object_verbs(
    object: Annotated[str, Query(min_length=1, max_length=64)],
    scene: Annotated[str | None, Query(max_length=32)] = None,
) -> dict:
    verbs = related_verbs(object, scene=scene)
    return {'ok': True, 'object': object, 'verbs': verbs, 'missing': not verbs}


@router.get("/glue-templates")
def corpus_glue_templates(
    noun: Annotated[str, Query(min_length=1, max_length=64)],
    scene: Annotated[str | None, Query(max_length=32)] = None,
    limit: Annotated[int, Query(ge=1, le=10)] = 4,
) -> dict:
    rows = glue_templates(noun, scene=scene, limit=limit)
    return {'ok': True, 'noun': noun, 'items': rows}


@router.get("/lesson")
def corpus_lesson(
    object: Annotated[str, Query(min_length=1, max_length=64)],
    scene: Annotated[str | None, Query(max_length=32)] = None,
    exam: Annotated[str | None, Query(max_length=16)] = None,
) -> dict:
    """拍照识物后的完整一课：物体 + 动词 + 名词句 + 动作句 + 胶水模板。"""
    return {
        'ok': True,
        'object': object,
        'scene': scene,
        'verbs': related_verbs(object, scene=scene),
        'noun_sentences': sentences_for_object(object, scene=scene, sentence_type='noun', exam=exam, limit=3),
        'action_sentences': sentences_for_object(object, scene=scene, sentence_type='action', exam=exam, limit=3),
        'glue_templates': glue_templates(object, scene=scene, limit=4),
    }


@router.get("/grammar-points")
def corpus_grammar_points(limit: Annotated[int, Query(ge=1, le=500)] = 200) -> dict:
    rows = grammar_points()
    return {'ok': True, 'items': rows[:limit], 'total': len(rows)}


class SourceRefIn(BaseModel):
    kind: str = ''
    pointer: str = ''


class RetrieveIn(BaseModel):
    material_type: str = 'reading'
    material_id: str = ''
    excerpt: str = ''
    passage: str = ''
    bind_object: str = ''
    scene: str = ''
    atoms: list[str] = Field(default_factory=list)
    level: str = ''
    exam: str = ''
    source_ref: SourceRefIn = Field(default_factory=SourceRefIn)


class LineIn(BaseModel):
    text: str = Field(min_length=1, max_length=4000)


@router.post("/line")
def corpus_line(body: LineIn) -> dict:
    """当前句的词条、关键句型高亮和转换测验。"""
    return match_text(body.text)


@router.post("/retrieve")
def corpus_retrieve(body: RetrieveIn) -> dict:
    """统一检索出口：各模块填 FocusContext，返回同一结构的语料内容包。

    命中 seed 语料时 ``matched=True``；未命中 ``matched=False``，
    由调用方决定是否走 LLM 兜底（兜底须限词表、记日志）。
    """
    context = body.model_dump()
    context['source_ref'] = body.source_ref.model_dump()
    return corpus_retrieval.retrieve(context)
