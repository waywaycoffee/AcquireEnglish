"""拍照识物伴学：语料库命中优先，未命中回退大模型生成。

语料来源见 shared/data/photo_learning_corpus.seed.jsonl，
提示词来源见 docs/prompts/aikua_photo_learning_prompts.json，
提炼流程见 docs/prompts/PHOTO_LEARNING_CORPUS_DISTILL.md。
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from typing import Any, Awaitable, Callable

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

# 危险场景不引导观察。词形先走语料库的 normalize_word。
_DANGER_WORDS = frozenset({
    'snake', 'wasp', 'hornet', 'bee', 'beehive', 'hive',
    'fire', 'flame', 'cliff', 'waterfall',
})
_SALES_RE = re.compile(
    r'\b(buy|price|discount|shop)\b|购买|价格|打折|推荐这款',
    re.IGNORECASE,
)
Reviewer = Callable[[dict[str, Any]], Awaitable[bool]]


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
        'quality_status': 'reviewed',
    }


def _is_danger(word: str) -> bool:
    return normalize_word(word) in _DANGER_WORDS


def safety_item(word: str, *, source: str, level: str) -> dict[str, Any]:
    """Fixed line for dangerous objects. Not a model draft, so it is already reviewed."""
    key = normalize_word(word) or word
    return {
        'word': key,
        'en': 'Stay back, please.',
        'zh': '先离远一点。',
        'ask': '',
        'emotion': emotion_for('讲解'),
        'origin': 'safety',
        'source': source,
        'level': level,
        'item_id': '',
        'match': 'safety',
        'media': '',
        'start': 0.0,
        'quality_status': 'reviewed',
    }


def local_contract_ok(item: dict[str, Any], *, require_ask: bool = True) -> bool:
    """Shape and safety gate. A failing line is not sent to the reviewer."""
    en = str(item.get('en') or '').strip()
    zh = str(item.get('zh') or '').strip()
    ask = str(item.get('ask') or '').strip()
    if not en or len(en.split()) > 22:
        return False
    if len(zh) > 20:
        return False
    if require_ask and not ask.endswith('?'):
        return False
    if ask and not ask.endswith('?'):
        return False
    if _SALES_RE.search(en) or _SALES_RE.search(zh):
        return False
    if _is_danger(str(item.get('word') or '')) and 'stay back' not in en.lower():
        return False
    return True


async def _ai_approves(item: dict[str, Any]) -> bool:
    """Fail closed: no key, bad JSON, or pass!=true means the line stays out."""
    from app.services.llm_env import resolve_deepseek

    llm = resolve_deepseek()
    if not llm.get('key'):
        return False
    import httpx

    system = (
        '你审核一句拍照识物英语。只回答 JSON：{"pass": true或false, "reason": "短原因"}。'
        '通过：紧扣物体的一句口语英文；中文不超过20字；ASK 是孩子能用单词或短句回答的问句；'
        '不判断毒性或能不能吃；不推荐商品。不通过就 pass=false。'
    )
    user = json.dumps(
        {
            'word': item.get('word'),
            'en': item.get('en'),
            'zh': item.get('zh'),
            'ask': item.get('ask'),
        },
        ensure_ascii=False,
    )
    try:
        async with httpx.AsyncClient(timeout=20.0) as client:
            response = await client.post(
                f"{llm['base']}/chat/completions",
                headers={
                    'Authorization': f"Bearer {llm['key']}",
                    'Content-Type': 'application/json',
                },
                json={
                    'model': llm['model'],
                    'temperature': 0,
                    'messages': [
                        {'role': 'system', 'content': system},
                        {'role': 'user', 'content': user},
                    ],
                },
            )
    except httpx.HTTPError:
        return False
    if response.status_code >= 400:
        return False
    try:
        content = str(
            (response.json().get('choices') or [{}])[0].get('message', {}).get('content', '')
        )
    except ValueError:
        return False
    match = re.search(r'\{.*\}', content, re.DOTALL)
    if not match:
        return False
    try:
        verdict = json.loads(match.group(0))
    except json.JSONDecodeError:
        return False
    return verdict.get('pass') is True


async def review_model_item(
    item: dict[str, Any],
    *,
    reviewer: Reviewer | None = None,
) -> dict[str, Any] | None:
    """Model lines enter the reply only after the local gate and an AI pass."""
    if not local_contract_ok(item):
        return None
    judge = reviewer or _ai_approves
    try:
        approved = await judge(item)
    except Exception:  # noqa: BLE001
        return None
    if not approved:
        return None
    reviewed = dict(item)
    reviewed['quality_status'] = 'ai_reviewed'
    return reviewed


def remember_reviewed(item: dict[str, Any], *, path: Path | None = None) -> None:
    """Append an AI-passed line to the imported corpus so the next lookup can hit it."""
    from photo_learning_corpus import IMPORTED_CORPUS_PATH, clear_corpus_cache

    target = path or IMPORTED_CORPUS_PATH
    row = {
        'id': f"ai-{item.get('source') or 'bbc'}-{item.get('word') or 'item'}-{item.get('level') or 'a2'}",
        'source': item.get('source') or 'bbc',
        'item_tag': item.get('word') or '',
        'level': item.get('level') or 'a2',
        'en': item.get('en') or '',
        'zh': item.get('zh') or '',
        'ask': item.get('ask') or '',
        'quality_status': 'ai_reviewed',
        'origin': 'llm',
    }
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open('a', encoding='utf-8') as handle:
        handle.write(json.dumps(row, ensure_ascii=False) + '\n')
    if path is None:
        clear_corpus_cache()


async def generate_item(
    word: str,
    *,
    source: str,
    level: str,
    reviewer: Reviewer | None = None,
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
    draft = {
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
        'quality_status': 'draft',
    }
    return await review_model_item(draft, reviewer=reviewer)


async def compose_photo_items(
    *,
    words: str | list[str],
    source: str | None = None,
    level: str | None = None,
    limit: int = MAX_ITEMS,
    allow_cross_source: bool = True,
    allow_llm: bool = True,
    reviewer: Reviewer | None = None,
    persist_reviewed: bool = True,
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
    items: list[dict[str, Any]] = []
    for row in hits:
        word = str(row.get('word') or row.get('item_tag') or '')
        if _is_danger(word):
            items.append(safety_item(word, source=source_key, level=level_key))
        else:
            items.append(_item_from_corpus(row))
    generated: list[str] = []
    if allow_llm and len(items) < limit:
        from app.services.llm_env import resolve_deepseek

        llm_ready = bool(resolve_deepseek().get('key'))
        for word in misses[: max(0, limit - len(items))]:
            if _is_danger(word):
                items.append(safety_item(word, source=source_key, level=level_key))
                continue
            if not llm_ready or len(generated) >= MAX_LLM_ITEMS:
                continue
            item = await generate_item(
                word,
                source=source_key,
                level=level_key,
                reviewer=reviewer,
            )
            if item is None:
                continue
            if persist_reviewed and item.get('quality_status') == 'ai_reviewed':
                remember_reviewed(item)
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
