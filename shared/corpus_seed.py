"""语料库种子数据的加载、校验与查询（无数据库也能跑）。

文件：shared/data/seeds/*.jsonl
用途：
1. 上线前用种子数据跑通「拍照 → 物体 → 动词 → 句型」链路；
2. MySQL 建好后，种子数据作为导入源，字段与 docs/sql/corpus.sql 对齐；
3. WorkBuddy 批量生产的增量数据沿用同一校验。
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Any, Iterable

SEED_DIR = Path(__file__).resolve().parent / 'data' / 'seeds'

SEED_FILES: dict[str, str] = {
    'object_verb': 'object_verb.seed.jsonl',
    'sentences': 'corpus_sentences.seed.jsonl',
    'glue_words': 'glue_words.seed.jsonl',
    'glue_templates': 'glue_templates.seed.jsonl',
    'synonyms': 'synonyms.seed.jsonl',
    'transforms': 'transforms.seed.jsonl',
    'grammar_points': 'grammar_points.seed.jsonl',
    'grammar_links': 'grammar_links.seed.jsonl',
    'phrases': 'phrases.seed.jsonl',
    'exam_questions': 'exam_questions.seed.jsonl',
    'text_sources': 'text_sources.seed.jsonl',
}

SENTENCE_TYPES = frozenset({'noun', 'action'})
GLUE_CATEGORIES = frozenset({'aux', 'power_verb', 'prep', 'conj', 'determiner'})
POS_TAGS = frozenset({'noun', 'verb', 'adj', 'adv', 'prep', 'conj', 'pron', 'det', 'other'})
CEFR = frozenset({'PreA1', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'})

# 最小归一化：只处理复数与常见同义实物，避免每次拍照都落空
_ALIASES = {
    'cups': 'cup', 'apples': 'apple', 'eggs': 'egg', 'bottles': 'bottle',
    'trees': 'tree', 'benches': 'bench', 'sofas': 'sofa', 'lamps': 'lamp',
    'knives': 'knife', 'pans': 'pan', 'carts': 'cart',
    'mug': 'cup', 'glasses': 'glass', 'kids': 'kid', 'children': 'kid',
}


def normalize_object(word: str) -> str:
    token = str(word or '').strip().lower()
    token = token.replace('-', ' ').strip()
    if not token:
        return ''
    if token in _ALIASES:
        return _ALIASES[token]
    if token.endswith('ies') and len(token) > 4:
        return token[:-3] + 'y'
    if token.endswith('es') and token[:-2] in _ALIASES:
        return _ALIASES[token[:-2]]
    if token.endswith('s') and token[:-1] in _ALIASES:
        return _ALIASES[token[:-1]]
    return token


@lru_cache(maxsize=len(SEED_FILES))
def load_seed(name: str) -> tuple[dict[str, Any], ...]:
    """读 JSONL；文件缺失返回空元组，坏行跳过（校验时单独报）。"""
    filename = SEED_FILES.get(name)
    if not filename:
        raise KeyError(f'unknown seed: {name}')
    path = SEED_DIR / filename
    imported = SEED_DIR / filename.replace('.seed.jsonl', '.imported.jsonl')
    rows: list[dict[str, Any]] = []
    for candidate in (path, imported):
        rows.extend(_read_jsonl(candidate))
    return tuple(rows)


def _read_jsonl(path: Path) -> list[dict[str, Any]]:
    if not path.is_file():
        return []
    rows: list[dict[str, Any]] = []
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if not line or line.startswith('//'):
            continue
        try:
            item = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(item, dict):
            rows.append(item)
    return rows


def _require(row: dict[str, Any], field: str, issues: list[str]) -> None:
    if not str(row.get(field) or '').strip():
        issues.append(f'missing:{field}')


def _check_cefr(value: Any, issues: list[str], field: str = 'cefr_level') -> None:
    if value and str(value) not in CEFR:
        issues.append(f'bad_cefr:{field}={value}')


def validate_row(name: str, row: dict[str, Any], index: int = 0) -> list[str]:
    issues: list[str] = []

    if name == 'object_verb':
        for field in ('scene', 'object_noun'):
            _require(row, field, issues)
        verbs = row.get('related_verbs')
        if not isinstance(verbs, list) or not (1 <= len(verbs) <= 3):
            issues.append('related_verbs:need_1_to_3')
        _check_cefr(row.get('cefr_level'), issues)

    elif name == 'sentences':
        _require(row, 'sentence_en', issues)
        _require(row, 'bind_object', issues)
        if str(row.get('sentence_type')) not in SENTENCE_TYPES:
            issues.append('bad_sentence_type')
        _check_cefr(row.get('cefr_level'), issues)
        words = row.get('core_words')
        if not isinstance(words, list) or not words:
            issues.append('core_words:empty')
        else:
            for word in words:
                if not isinstance(word, dict) or not word.get('word'):
                    issues.append('core_words:bad_item')
                    continue
                if str(word.get('pos')) not in POS_TAGS:
                    issues.append(f'core_words:bad_pos={word.get("pos")}')

    elif name == 'glue_words':
        _require(row, 'word', issues)
        if str(row.get('category')) not in GLUE_CATEGORIES:
            issues.append('bad_category')
        _check_cefr(row.get('cefr'), issues, 'cefr')

    elif name == 'glue_templates':
        if not str(row.get('template_text') or '').strip():
            issues.append('missing:template_text')
        elif '{noun}' not in str(row['template_text']):
            issues.append('template:missing_noun_slot')
        _check_cefr(row.get('cefr_level'), issues)

    elif name == 'synonyms':
        for field in ('base_word', 'advanced_word'):
            _require(row, field, issues)
        if str(row.get('pos')) not in POS_TAGS:
            issues.append('bad_pos')

    elif name == 'transforms':
        for field in ('base_pattern', 'advanced_pattern'):
            _require(row, field, issues)
        _check_cefr(row.get('target_cefr'), issues, 'target_cefr')

    elif name == 'grammar_points':
        for field in ('point_id', 'name', 'category'):
            _require(row, field, issues)
        _check_cefr(row.get('cefr'), issues, 'cefr')

    elif name == 'grammar_links':
        _require(row, 'pattern', issues)
        _require(row, 'point_id', issues)
        if str(row.get('point_id') or '') not in valid_point_ids():
            issues.append('point_id:unknown')

    elif name == 'phrases':
        _require(row, 'base_word', issues)
        _require(row, 'phrase', issues)
        if str(row.get('pos')) not in POS_TAGS:
            issues.append('bad_pos')
        _check_cefr(row.get('cefr'), issues, 'cefr')

    elif name == 'text_sources':
        for field in ('source_key', 'title'):
            _require(row, field, issues)
        if str(row.get('source_type') or '') not in {'ai_original', 'authorized', 'adapted'}:
            issues.append('bad_source_type')
        if str(row.get('risk_level') or 'low') not in {'low', 'medium', 'high'}:
            issues.append('bad_risk_level')

    elif name == 'exam_questions':
        _require(row, 'stem', issues)
        _require(row, 'answer', issues)
        _check_cefr(row.get('cefr_level'), issues)
        options = row.get('options')
        if not isinstance(options, list) or not options:
            issues.append('options:empty')
        else:
            keys = {str(o.get('key')) for o in options if isinstance(o, dict)}
            answer = str(row.get('answer') or '').split('|')[0].split(':')[-1].strip().upper()
            if answer and answer not in keys:
                issues.append('answer_not_in_options')

    return issues


def validate_seeds() -> dict[str, dict[str, Any]]:
    report: dict[str, dict[str, Any]] = {}
    for name in SEED_FILES:
        rows = load_seed(name)
        errors: list[str] = []
        for index, row in enumerate(rows):
            for issue in validate_row(name, row, index):
                errors.append(f'#{index}:{issue}')
        report[name] = {'rows': len(rows), 'errors': errors}
    return report


def stats() -> dict[str, int]:
    return {name: len(load_seed(name)) for name in SEED_FILES}


def sentences_for_object(
    obj: str,
    scene: str | None = None,
    sentence_type: str | None = None,
    exam: str | None = None,
    level: str | None = None,
    limit: int = 6,
) -> list[dict[str, Any]]:
    key = normalize_object(obj)
    if not key:
        return []
    out: list[dict[str, Any]] = []
    for row in load_seed('sentences'):
        if normalize_object(row.get('bind_object', '')) != key:
            continue
        if scene and scene not in (row.get('scene_tags') or []):
            continue
        if sentence_type and row.get('sentence_type') != sentence_type:
            continue
        if exam and exam not in (row.get('exams') or []):
            continue
        if level and row.get('cefr_level') != level:
            continue
        out.append(dict(row))
    out.sort(key=lambda r: (r.get('cefr_level') or 'C1', r.get('sentence_type') != 'noun'))
    return out[:max(0, limit)]


def related_verbs(obj: str, scene: str | None = None) -> list[str]:
    key = normalize_object(obj)
    for row in load_seed('object_verb'):
        if normalize_object(row.get('object_noun', '')) != key:
            continue
        if scene and row.get('scene') != scene:
            continue
        return list(row.get('related_verbs') or [])
    return []


def glue_templates(noun: str, scene: str | None = None, limit: int = 4) -> list[dict[str, Any]]:
    key = normalize_object(noun)
    out: list[dict[str, Any]] = []
    for row in load_seed('glue_templates'):
        if scene and row.get('scene_tag') not in (scene, 'general'):
            continue
        text = str(row.get('template_text') or '').replace('{noun}', key)
        item = dict(row)
        item['filled'] = text
        out.append(item)
    out.sort(key=lambda r: (r.get('cefr_level') or 'C1', r.get('scene_tag') != (scene or 'general')))
    return out[:max(0, limit)]


def grammar_points() -> list[dict[str, Any]]:
    return [dict(row) for row in load_seed('grammar_points')]


def valid_point_ids() -> set[str]:
    return {str(row.get('point_id')) for row in load_seed('grammar_points')}


def grammar_for_patterns(patterns: Iterable[str]) -> list[dict[str, Any]]:
    """按命中句的句型挂接语法点；同一 point_id 去重，返回旁挂卡片字段。"""
    wanted = {str(p or '').strip() for p in patterns if str(p or '').strip()}
    if not wanted:
        return []
    points = {str(r.get('point_id')): r for r in load_seed('grammar_points')}
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    for link in load_seed('grammar_links'):
        if str(link.get('pattern') or '') not in wanted:
            continue
        pid = str(link.get('point_id') or '')
        if pid in seen or pid not in points:
            continue
        seen.add(pid)
        point = points[pid]
        out.append({
            'point_id': pid,
            'name': point.get('name'),
            'category': point.get('category'),
            'cefr': point.get('cefr'),
            'exams': point.get('exams') or [],
            'description': point.get('description'),
            'note': link.get('note') or '',
        })
    return out


def phrases_for(
    word: str,
    scene: str | None = None,
    limit: int = 4,
) -> list[dict[str, Any]]:
    """按锚点词取固定搭配 / 语块；场景命中标签者排前，不命中也保留。"""
    key = normalize_object(word)
    if not key:
        return []
    out: list[dict[str, Any]] = []
    for row in load_seed('phrases'):
        if normalize_object(row.get('base_word', '')) != key:
            continue
        tags = row.get('scene_tags') or []
        scene_score = 1 if scene and scene in tags else 0
        item = dict(row)
        item['scene_score'] = scene_score
        out.append(item)
    out.sort(key=lambda r: (-r['scene_score'], r.get('cefr') or 'C1'))
    for item in out:
        item.pop('scene_score', None)
    return out[:max(0, limit)]


def synonyms_for(word: str, pos: str | None = None) -> list[dict[str, Any]]:
    key = normalize_object(word)
    return [
        dict(row) for row in load_seed('synonyms')
        if normalize_object(row.get('base_word', '')) == key
        and (not pos or row.get('pos') == pos)
    ]


def transforms_for(base_pattern: str | None = None, target_cefr: str | None = None) -> list[dict[str, Any]]:
    out = []
    for row in load_seed('transforms'):
        if base_pattern and row.get('base_pattern') != base_pattern:
            continue
        if target_cefr and row.get('target_cefr') != target_cefr:
            continue
        out.append(dict(row))
    return out
