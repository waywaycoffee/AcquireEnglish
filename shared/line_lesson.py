"""Match a line to rewritten pattern, gloss, transform, and expression lessons.

The catalog is original teaching copy. It does not store textbook sentences.
"""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path

_PATH = (
    Path(__file__).resolve().parents[1]
    / 'apps'
    / 'mobile'
    / 'assets'
    / 'data'
    / 'line_lessons.json'
)

_TOKEN = re.compile(r"[A-Za-z0-9']+")


def _norm_answer(value: str) -> str:
    text = value.strip().lower().replace('’', "'")
    text = re.sub(r'\s+', ' ', text)
    return text.strip(' .?!')


def answers_match(given: str, expected: str) -> bool:
    return _norm_answer(given) == _norm_answer(expected)


@lru_cache(maxsize=1)
def catalog() -> dict:
    return json.loads(_PATH.read_text(encoding='utf-8'))


def _cue_pattern(cue: str) -> re.Pattern[str]:
    return re.compile(
        r'(?<![A-Za-z])' + re.escape(cue) + r'(?![A-Za-z])',
        re.IGNORECASE,
    )


def cue_ranges(text: str) -> list[dict]:
    claimed: list[tuple[int, int]] = []
    found: list[dict] = []
    patterns = sorted(
        catalog()['patterns'],
        key=lambda row: len(row['cue']),
        reverse=True,
    )
    for row in patterns:
        matches = list(_cue_pattern(row['cue']).finditer(text))
        if len(matches) < int(row.get('minCount') or 1):
            continue
        spans = []
        for match in matches:
            span = (match.start(), match.end())
            if any(span[0] < end and span[1] > start for start, end in claimed):
                continue
            spans.append(span)
        if len(spans) < int(row.get('minCount') or 1):
            continue
        for start, end in spans:
            claimed.append((start, end))
            found.append({
                'start': start,
                'end': end,
                'patternId': row['id'],
            })
    found.sort(key=lambda item: item['start'])
    return found


def _glosses(text: str) -> list[dict]:
    seen: set[str] = set()
    rows = []
    by_word = {row['word']: row for row in catalog()['glosses']}
    for match in _TOKEN.finditer(text):
        word = match.group(0).lower().replace('’', "'")
        row = by_word.get(word)
        if not row or word in seen:
            continue
        seen.add(word)
        rows.append(row)
    return rows


def _pattern_hits(text: str) -> list[dict]:
    ranges = cue_ranges(text)
    by_id: dict[str, dict] = {}
    catalog_by_id = {row['id']: row for row in catalog()['patterns']}
    for span in ranges:
        row = catalog_by_id[span['patternId']]
        hit = by_id.setdefault(row['id'], {
            'id': row['id'],
            'name': row['name'],
            'level': row['level'],
            'explain': row['explain'],
            'example': row['example'],
            'transform': row['transform'],
            'ranges': [],
        })
        hit['ranges'].append({'start': span['start'], 'end': span['end']})
    return list(by_id.values())


def match_sentence(text: str) -> dict:
    patterns = _pattern_hits(text)
    primary = patterns[0] if patterns else None
    return {
        'sentence': text.strip(),
        'patterns': patterns,
        'glosses': _glosses(text),
        'quiz': None if primary is None else primary['transform'],
    }


def match_text(text: str) -> dict:
    pieces = [
        piece.strip()
        for piece in re.split(r'(?<=[.!?])\s+', text.strip())
        if piece.strip()
    ]
    sentences = []
    for piece in pieces or ([text.strip()] if text.strip() else []):
        hit = match_sentence(piece)
        if hit['patterns']:
            sentences.append(hit)
    return {
        'ok': True,
        'glosses': _glosses(text),
        'ranges': cue_ranges(text),
        'sentences': sentences,
    }


def patterns() -> list[dict]:
    return list(catalog()['patterns'])


def expressions() -> list[dict]:
    return list(catalog()['expressions'])
