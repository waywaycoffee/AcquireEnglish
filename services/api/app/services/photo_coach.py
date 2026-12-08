"""拍照识物伴学：语料库命中优先，未命中回退大模型生成。

语料来源见 shared/data/photo_learning_corpus.seed.jsonl，
提示词来源见 docs/prompts/aikua_photo_learning_prompts.json，
提炼流程见 docs/prompts/PHOTO_LEARNING_CORPUS_DISTILL.md。
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any

def _shared_dir() -> Path:
    """Locate repo ``shared/`` (works for both repo tree and /opt deploy tree)."""
    for base in Path(__file__).resolve().parents:
        candidate = base / 'shared' / 'aikua_photo_learning.py'
        if candidate.is_file():
            return base / 'shared'
    return Path(__file__).resolve().parents[4] / 'shared'


_SHARED = _shared_dir()
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

from aikua_photo_learning import (  # noqa: E402
    compose_photo_coach_prompt,
    emotion_for,
    list_levels,
    list_sources,
    load_photo_pack,
    normalize_level,
    normalize_source,
    normalize_words,
    parse_photo_output,
)
from photo_learning_corpus import (  # noqa: E402
    lookup_many,
    normalize_word,
    stats as corpus_stats,
)

MAX_ITEMS = 6
MAX_LLM_ITEMS = 3


def _item_from_corpus(row: dict[str, Any]) -> dict[str, Any]:
    return {
        'word': row.get('word') or row.get('item_tag') or '',
        'en': row.get('en') or '',
        'zh': row.get('zh') or '',
        'ask': row.get('ask') or '',
        'emotion': emotion_for('讲解'),
        'origin': 'corpus',
        'source': row.get('source') or '',
        'level': row.get('level') or '',
        'item_id': row.get('id') or '',
        'match': row.get('match') or '',
        'media': row.get('media') or '',
        'start': float(row.get('start') or 0.0),
    }


async def generate_item(
    word: str,
    *,
    source: str,
    level: str,
) -> dict[str, Any] | None:
    """Fallback generation for a word missing from the corpus."""
    key = normalize_word(word)
    if not key:
        return None
    from app.services.llm_env import resolve_deepseek

    llm = resolve_deepseek()
    if not llm.get('key'):
        return None
    prompt = compose_photo_coach_prompt(source=source, level=level, words=[key])
    import httpx

    try:
        async with httpx.AsyncClient(timeout=25.0) as client:
            response = await client.post(
                f"{llm['base']}/chat/completions",
                headers={
                    'Authorization': f"Bearer {llm['key']}",
                    'Content-Type': 'application/json',
                },
                json={
                    'model': llm['model'],
                    'temperature': 0.4,
                    'messages': [
                        {'role': 'system', 'content': prompt},
                        {'role': 'user', 'content': key},
                    ],
                },
            )
    except httpx.HTTPError:
        return None
    if response.status_code >= 400:
        return None
    try:
        content = (response.json().get('choices') or [{}])[0].get('message', {}).get('content', '')
    except ValueError:
        return None
    parsed = parse_photo_output(str(content))
    if not parsed.get('en'):
        return None
    return {
        'word': key,
        'en': parsed['en'],
        'zh': parsed['zh'],
        'ask': parsed['ask'],
        'emotion': parsed['emotion'] if parsed['emotion'] in load_photo_pack()['emotions'] else emotion_for('讲解'),
        'origin': 'llm',
        'source': source,
        'level': level,
        'item_id': '',
        'match': 'generated',
        'media': '',
        'start': 0.0,
    }


async def compose_photo_items(
    *,
    words: str | list[str],
    source: str | None = None,
    level: str | None = None,
    limit: int = MAX_ITEMS,
    allow_cross_source: bool = True,
    allow_llm: bool = True,
) -> dict[str, Any]:
    pack = load_photo_pack()
    source_key = normalize_source(source or pack['default_source'])
    level_key = normalize_level(level or pack['default_level'])
    word_list = normalize_words(words)
    limit = max(1, min(int(limit or MAX_ITEMS), MAX_ITEMS))
    hits, misses = lookup_many(
        word_list,
        source=source_key,
        level=level_key,
        limit=limit,
        allow_cross_source=allow_cross_source,
    )
    items = [_item_from_corpus(row) for row in hits]
    generated: list[str] = []
    if allow_llm and len(items) < limit:
        from app.services.llm_env import resolve_deepseek

        if resolve_deepseek().get('key'):
            for word in misses[: max(0, limit - len(items))]:
                if len(generated) >= MAX_LLM_ITEMS:
                    break
                item = await generate_item(word, source=source_key, level=level_key)
                if item is None:
                    continue
                items.append(item)
                generated.append(word)
    generated_words = [item['word'] for item in items if item['origin'] == 'llm']
    served = {normalize_word(item['word']) for item in items}
    missing = [word for word in word_list if normalize_word(word) not in served]
    return {
        'source': source_key,
        'source_label': pack['sources'][source_key]['label'],
        'level': level_key,
        'words': word_list,
        'items': items[:limit],
        'generated': generated_words,
        'missing': missing,
        'corpus': corpus_stats(),
    }


def options() -> dict[str, Any]:
    pack = load_photo_pack()
    return {
        'app_name': pack['app_name'],
        'version': pack['version'],
        'default_source': pack['default_source'],
        'default_level': pack['default_level'],
        'sources': list_sources(),
        'levels': list_levels(),
        'emotions': pack['emotions'],
        'corpus': corpus_stats(),
    }
