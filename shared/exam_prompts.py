"""试卷拆解 / 题库生成 prompt pack loader.

Source of truth: docs/prompts/exam_decompose_prompts.json

约定：所有 prompt 只产出结构化 JSON；本模块负责取 prompt、渲染变量、
以及把模型返回的题目规整成可以直接入库的形状。校验失败不抛异常给调用方，
而是收集 issues，交由上层决定人工复核还是丢弃。
"""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

_PACK_PATH = (
    Path(__file__).resolve().parents[1]
    / 'docs'
    / 'prompts'
    / 'exam_decompose_prompts.json'
)

Q_TYPES = frozenset({'single', 'cloze', 'correction', 'reading', 'fill', 'writing'})
CEFR_LEVELS = frozenset({'A1', 'A2', 'B1', 'B2', 'C1', 'PreA1'})

_FALLBACK_PACK: dict[str, Any] = {
    'prompts': {
        'decompose_english_paper': {
            'system': 'You structure English exam papers. Output a JSON array only.',
            'user_template': '拆解试卷，只输出 JSON 数组。\n\n试卷文本：\n{{text}}',
        },
        'tag_question': {
            'system': 'You tag exam questions.',
            'user_template': '打标并只输出 JSON。\n\n题目：\n{{question_json}}',
        },
    }
}

_FENCE_RE = re.compile(r'^```(?:json)?\s*|\s*```$', re.IGNORECASE)
_PLACEHOLDER_RE = re.compile(r'\{\{(\w+)\}\}')


def _load_pack() -> dict[str, Any]:
    if not _PACK_PATH.exists():
        return _FALLBACK_PACK
    try:
        return json.loads(_PACK_PATH.read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError):
        return _FALLBACK_PACK


@lru_cache(maxsize=1)
def pack() -> dict[str, Any]:
    return _load_pack()


def prompt_names() -> list[str]:
    return sorted(pack().get('prompts', {}).keys())


def compose_prompt(name: str, **variables: Any) -> dict[str, str]:
    """返回 {'system': ..., 'user': ...}；未知变量保持占位符不替换。"""
    entry = pack().get('prompts', {}).get(name)
    if not entry:
        raise KeyError(f'unknown prompt: {name}')

    def repl(match: re.Match[str]) -> str:
        key = match.group(1)
        if key not in variables:
            return match.group(0)
        value = variables[key]
        if not isinstance(value, str):
            value = json.dumps(value, ensure_ascii=False)
        return value

    return {
        'system': str(entry.get('system', '')).strip(),
        'user': _PLACEHOLDER_RE.sub(repl, str(entry.get('user_template', ''))).strip(),
    }


def extract_json(raw: str | list | dict) -> Any:
    """从模型输出里取出 JSON；容忍 ``` 围栏和前后废话。"""
    if isinstance(raw, (list, dict)):
        return raw
    text = str(raw or '').strip()
    text = _FENCE_RE.sub('', text).strip()
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        pass
    starts = [i for i in (text.find('['), text.find('{')) if i >= 0]
    if not starts:
        return None
    start = min(starts)
    for end in range(len(text), start, -1):
        chunk = text[start:end]
        if chunk[-1] not in ']}':
            continue
        try:
            return json.loads(chunk)
        except json.JSONDecodeError:
            continue
    return None


def _clean_option(item: Any) -> dict[str, str] | None:
    if isinstance(item, dict):
        key = str(item.get('key') or item.get('label') or '').strip().upper()
        text = str(item.get('text') or item.get('content') or '').strip()
        if key and text:
            return {'key': key[:2], 'text': text}
        return None
    if isinstance(item, str):
        text = item.strip()
        match = re.match(r'^([A-Ga-g])\s*[.、):：]\s*(.+)$', text)
        if match:
            return {'key': match.group(1).upper(), 'text': match.group(2).strip()}
        if text:
            return {'key': chr(65 + 0), 'text': text}
    return None


def normalize_question(raw: Any, index: int = 0) -> tuple[dict[str, Any] | None, list[str]]:
    """规整单题；返回 (question, issues)。结构不可修复时 question=None。"""
    issues: list[str] = []
    if not isinstance(raw, dict):
        return None, ['not_an_object']

    stem = str(raw.get('stem') or '').strip()
    if not stem:
        return None, ['empty_stem']

    q_type = str(raw.get('q_type') or '').strip().lower()
    if q_type not in Q_TYPES:
        issues.append(f'bad_q_type:{q_type or "empty"}')
        q_type = 'reading' if len(stem) > 80 else 'single'

    cefr = str(raw.get('cefr_level') or '').strip().upper()
    if cefr and cefr not in CEFR_LEVELS:
        issues.append(f'bad_cefr:{cefr}')
        cefr = ''

    try:
        difficulty = int(raw.get('difficulty') or 2)
    except (TypeError, ValueError):
        difficulty = 2
        issues.append('bad_difficulty')
    difficulty = min(3, max(1, difficulty))

    options_raw = raw.get('options') or []
    options: list[dict[str, str]] = []
    if isinstance(options_raw, list):
        for pos, item in enumerate(options_raw):
            opt = _clean_option(item)
            if not opt:
                issues.append(f'bad_option:{pos}')
                continue
            if not opt['key'] or len(opt['key']) != 1:
                opt['key'] = chr(65 + len(options))
            options.append(opt)
    elif options_raw:
        issues.append('options_not_list')

    answer = str(raw.get('answer') or '').strip()
    needs_review = bool(raw.get('needs_review')) or not answer
    if answer and options:
        keys = {opt['key'] for opt in options}
        first = answer.split('|')[0]
        if first and first.split(':')[-1].strip().upper() not in keys:
            issues.append('answer_not_in_options')
            needs_review = True
    if not options and q_type in {'single', 'cloze', 'reading'}:
        issues.append('missing_options')
        needs_review = True

    words = raw.get('word_ids') or []
    word_ids = [str(w).strip().lower() for w in words if str(w).strip()] if isinstance(words, list) else []

    question = {
        'section_no': raw.get('section_no'),
        'q_no': raw.get('q_no') if raw.get('q_no') is not None else index + 1,
        'q_type': q_type,
        'stem_group': str(raw.get('stem_group') or '').strip(),
        'passage': str(raw.get('passage') or '').strip(),
        'stem': stem,
        'original_stem': str(raw.get('original_stem') or '').strip(),
        'options': options,
        'answer': answer,
        'analysis': str(raw.get('analysis') or '').strip(),
        'point_id': str(raw.get('point_id') or '').strip(),
        'sub_point': str(raw.get('sub_point') or '').strip(),
        'cefr_level': cefr,
        'difficulty': difficulty,
        'word_ids': word_ids,
        'needs_review': needs_review,
    }
    return question, issues


def normalize_questions(raw: Any) -> tuple[list[dict[str, Any]], list[str]]:
    """批量规整：丢弃结构不可修的题，按 (q_no, stem) 去重，输出问题清单。"""
    items = raw
    if isinstance(raw, dict):
        items = raw.get('questions') or raw.get('items') or []
    if not isinstance(items, list):
        return [], ['not_a_list']

    out: list[dict[str, Any]] = []
    issues: list[str] = []
    seen: set[tuple[Any, str]] = set()
    for index, item in enumerate(items):
        question, item_issues = normalize_question(item, index)
        for issue in item_issues:
            issues.append(f'#{index}:{issue}')
        if question is None:
            continue
        dedupe_key = (question['q_no'], question['stem'])
        if dedupe_key in seen:
            issues.append(f'#{index}:duplicate')
            continue
        seen.add(dedupe_key)
        out.append(question)
    return out, issues
