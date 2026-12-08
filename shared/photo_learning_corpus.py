"""拍照识物英语语料库：JSONL 行式存储 + 按物体/素材源/难度检索。

语料由 tools/photo_learning/srt_to_corpus.py 从纪录片 / 生活口语 / 启蒙视频字幕
提炼生成，行格式见 docs/PHOTO_LEARNING_COACH.md。

检索顺序（命中即返回）：
1. 同源 + 同词 + 同难度
2. 同源 + 同词（任意难度，取最接近的一档）
3. 别名 / 复数归一化后重试
4. 跨源同词（除非 allow_cross_source=False）
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path
from typing import Any, Iterable

SOURCE_KEYS: tuple[str, ...] = ('bbc', 'bob', 'volka', 'other', 'atlas')
LEVEL_ORDER: tuple[str, ...] = ('a1', 'a2', 'b1', 'b2')

DEFAULT_CORPUS_PATH = Path(__file__).resolve().parent / 'data' / 'photo_learning_corpus.seed.jsonl'
IMPORTED_CORPUS_PATH = DEFAULT_CORPUS_PATH.with_name('photo_learning_corpus.imported.jsonl')

# 只做最小同义词映射，避免把语料扩成一张巨型词表。
SYNONYMS: dict[str, str] = {
    'puppy': 'dog',
    'doggy': 'dog',
    'kitten': 'cat',
    'kitty': 'cat',
    'bunny': 'rabbit',
    'birdie': 'bird',
    'tree trunk': 'tree',
    'rock': 'stone',
    'brook': 'stream',
    'creek': 'stream',
    'sofa': 'couch',
    'bike': 'bicycle',
    'cycle': 'bicycle',
    'trousers': 'pants',
    'sneakers': 'shoe',
    'sneaker': 'shoe',
}

_WORD_RE = re.compile(r"[^a-z'\-\s]")


def normalize_word(word: str) -> str:
    value = _WORD_RE.sub('', (word or '').strip().lower())
    value = re.sub(r'\s+', ' ', value).strip()
    value = SYNONYMS.get(value, value)
    if value.endswith('ies') and len(value) > 4:
        value = value[:-3] + 'y'
    elif value.endswith('es') and len(value) > 4 and value[:-2].endswith(('s', 'x', 'ch', 'sh')):
        value = value[:-2]
    elif value.endswith('s') and len(value) > 3 and not value.endswith('ss'):
        value = value[:-1]
    return SYNONYMS.get(value, value)


def normalize_level(level: str | None) -> str:
    value = (level or '').strip().lower()
    mapping = {
        '入门': 'a1',
        '初中': 'a2',
        '高中': 'b1',
        '雅思': 'b2',
        'beginner': 'a1',
        'intermediate': 'a2',
        'advanced': 'b1',
        'ielts': 'b2',
    }
    value = mapping.get(value, value)
    return value if value in LEVEL_ORDER else 'a2'


def normalize_source(source: str | None) -> str:
    value = (source or '').strip().lower()
    aliases = {
        'documentary': 'bbc',
        'nature': 'bbc',
        'bob-in-canadian': 'bob',
        'bobincanadian': 'bob',
        'canadian': 'bob',
        'word_atlas': 'atlas',
        'atlas': 'atlas',
    }
    value = aliases.get(value, value)
    return value if value in SOURCE_KEYS else 'bbc'


def _level_distance(a: str, b: str) -> int:
    try:
        return abs(LEVEL_ORDER.index(a) - LEVEL_ORDER.index(b))
    except ValueError:
        return 9


@dataclass(frozen=True)
class CorpusRow:
    id: str
    source: str
    item_tag: str
    level: str
    en: str
    zh: str = ''
    ask: str = ''
    topic: str = ''
    media: str = ''
    start: float = 0.0
    aliases: tuple[str, ...] = field(default_factory=tuple)
    tags: tuple[str, ...] = field(default_factory=tuple)

    def to_dict(self) -> dict[str, Any]:
        return {
            'id': self.id,
            'source': self.source,
            'item_tag': self.item_tag,
            'level': self.level,
            'en': self.en,
            'zh': self.zh,
            'ask': self.ask,
            'topic': self.topic,
            'media': self.media,
            'start': self.start,
            'aliases': list(self.aliases),
            'tags': list(self.tags),
        }


def build_row(raw: dict[str, Any], *, fallback_id: str = '') -> CorpusRow | None:
    """Validate one dict into :class:`CorpusRow`; return None when unusable."""
    if not isinstance(raw, dict):
        return None
    en = str(raw.get('en') or '').strip()
    tag = normalize_word(str(raw.get('item_tag') or raw.get('word') or ''))
    if not en or not tag:
        return None
    source = normalize_source(str(raw.get('source') or 'bbc'))
    level = normalize_level(str(raw.get('level') or 'a2'))
    row_id = str(raw.get('id') or fallback_id or f'{source}-{tag}-{level}')
    aliases_raw = raw.get('aliases') or []
    aliases = (
        tuple(
            dict.fromkeys(
                a for a in (normalize_word(str(x)) for x in aliases_raw)
                if a and a != tag
            )
        )
        if isinstance(aliases_raw, list)
        else ()
    )
    tags_raw = raw.get('tags') or []
    tags = tuple(str(x).strip() for x in tags_raw if str(x or '').strip()) if isinstance(tags_raw, list) else ()
    try:
        start = float(raw.get('start') or 0.0)
    except (TypeError, ValueError):
        start = 0.0
    return CorpusRow(
        id=row_id,
        source=source,
        item_tag=tag,
        level=level,
        en=en,
        zh=str(raw.get('zh') or '').strip(),
        ask=str(raw.get('ask') or '').strip(),
        topic=str(raw.get('topic') or '').strip(),
        media=str(raw.get('media') or '').strip(),
        start=start,
        aliases=aliases,
        tags=tags,
    )


def load_corpus(path: str | Path | None = None) -> list[CorpusRow]:
    """Read a JSONL corpus file; bad lines are skipped, never raises on content."""
    target = Path(path) if path else DEFAULT_CORPUS_PATH
    if not target.is_file():
        return []
    rows: list[CorpusRow] = []
    seen: set[tuple[str, str, str]] = set()
    try:
        text = target.read_text(encoding='utf-8')
    except OSError:
        return []
    for index, line in enumerate(text.splitlines()):
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        try:
            raw = json.loads(line)
        except json.JSONDecodeError:
            continue
        row = build_row(raw, fallback_id=f'{target.stem}-{index}')
        if row is None:
            continue
        key = (row.source, row.item_tag, row.en.lower())
        if key in seen:
            continue
        seen.add(key)
        rows.append(row)
    return rows


@lru_cache(maxsize=8)
def _cached_rows(path_str: str, mtime: float) -> tuple[CorpusRow, ...]:
    return tuple(load_corpus(path_str))


def _mtime(path: Path) -> float:
    try:
        return path.stat().st_mtime
    except OSError:
        return 0.0


@lru_cache(maxsize=2)
def _cached_default(seed_mtime: float, imported_mtime: float) -> tuple[CorpusRow, ...]:
    del seed_mtime, imported_mtime
    rows = load_corpus(DEFAULT_CORPUS_PATH)
    if IMPORTED_CORPUS_PATH.is_file():
        rows.extend(load_corpus(IMPORTED_CORPUS_PATH))
    seen: set[tuple[str, str, str]] = set()
    merged: list[CorpusRow] = []
    for row in rows:
        key = (row.source, row.item_tag, row.en.lower())
        if key in seen:
            continue
        seen.add(key)
        merged.append(row)
    return tuple(merged)


def get_corpus(path: str | Path | None = None) -> list[CorpusRow]:
    if path is not None:
        target = Path(path)
        try:
            mtime = target.stat().st_mtime
        except OSError:
            return []
        return list(_cached_rows(str(target), mtime))
    return list(_cached_default(_mtime(DEFAULT_CORPUS_PATH), _mtime(IMPORTED_CORPUS_PATH)))


def clear_corpus_cache() -> None:
    _cached_rows.cache_clear()
    _cached_default.cache_clear()


def _match(
    rows: Iterable[CorpusRow],
    word: str,
    *,
    source: str | None,
    level: str,
    allow_cross_source: bool,
) -> tuple[CorpusRow, str] | None:
    source_key = normalize_source(source) if source else None
    candidates: list[CorpusRow] = []
    for row in rows:
        names = {row.item_tag, *row.aliases}
        if word not in names:
            continue
        if source_key and row.source != source_key and not allow_cross_source:
            continue
        candidates.append(row)
    if not candidates:
        return None
    exact = [
        row
        for row in candidates
        if row.level == level and (not source_key or row.source == source_key)
    ]
    if exact:
        return exact[0], 'exact'
    same_source = [row for row in candidates if not source_key or row.source == source_key]
    if same_source:
        best = min(same_source, key=lambda row: _level_distance(row.level, level))
        return best, 'source_level_shift'
    best = min(candidates, key=lambda row: _level_distance(row.level, level))
    return best, 'cross_source'


def lookup(
    word: str,
    *,
    source: str | None = None,
    level: str | None = None,
    rows: list[CorpusRow] | None = None,
    allow_cross_source: bool = True,
) -> dict[str, Any] | None:
    """Return ``{...row fields, 'origin': 'corpus', 'match': kind}`` or None."""
    word_key = normalize_word(word)
    if not word_key:
        return None
    data = rows if rows is not None else get_corpus()
    if not data:
        return None
    hit = _match(
        data,
        word_key,
        source=source,
        level=normalize_level(level),
        allow_cross_source=allow_cross_source,
    )
    if hit is None:
        return None
    row, kind = hit
    payload = row.to_dict()
    payload['origin'] = 'corpus'
    payload['match'] = kind
    payload['word'] = word_key
    return payload


def lookup_many(
    words: Iterable[str],
    *,
    source: str | None = None,
    level: str | None = None,
    limit: int = 4,
    allow_cross_source: bool = True,
) -> tuple[list[dict[str, Any]], list[str]]:
    """Return ``(hits, misses)`` so callers know what to generate with the LLM."""
    rows = get_corpus()
    hits: list[dict[str, Any]] = []
    misses: list[str] = []
    seen: set[str] = set()
    for word in words:
        key = normalize_word(word)
        if not key or key in seen:
            continue
        seen.add(key)
        if len(hits) >= limit:
            break
        item = lookup(
            key,
            source=source,
            level=level,
            rows=rows,
            allow_cross_source=allow_cross_source,
        )
        if item is None:
            misses.append(key)
        else:
            hits.append(item)
    return hits, misses


def stats(rows: list[CorpusRow] | None = None) -> dict[str, Any]:
    data = rows if rows is not None else get_corpus()
    by_source: dict[str, int] = {key: 0 for key in SOURCE_KEYS}
    tags: set[str] = set()
    for row in data:
        by_source[row.source] = by_source.get(row.source, 0) + 1
        tags.add(row.item_tag)
    return {
        'rows': len(data),
        'items': len(tags),
        'by_source': by_source,
        'sample_items': sorted(tags)[:20],
    }
