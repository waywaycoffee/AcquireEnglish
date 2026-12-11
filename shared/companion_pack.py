"""把语料库里已经有的句子收成伴读预置稿。

不调用模型。视频、文章、绘本的当前句只要对上语料库的词，就挂上这份稿子：
讲解来自语料句的中文、句型和例句；提问是把这句里的词挖空，答案就是语料里的原词。
对不上的词没有稿子。
"""

from __future__ import annotations

import re
from typing import Any

import corpus_seed


def _cloze(sentence: str, word: str) -> tuple[str, str] | None:
    text = (sentence or '').strip()
    token = (word or '').strip()
    if not text or not token:
        return None
    pattern = re.compile(rf'\b{re.escape(token)}\b', re.IGNORECASE)
    if not pattern.search(text):
        return None
    return pattern.sub('____', text, count=1), token


def _noun_sentence(sentences: list[dict[str, Any]]) -> dict[str, Any] | None:
    for row in sentences:
        if row.get('sentence_type') == 'noun' and str(row.get('sentence_en') or '').strip():
            return row
    for row in sentences:
        if str(row.get('sentence_en') or '').strip():
            return row
    return None


def script_for_lemma(
    lemma: str,
    *,
    scene: str | None = None,
    level: str | None = None,
) -> dict[str, Any] | None:
    """One preset script for a corpus object. None when the corpus has no sentence."""
    key = corpus_seed.normalize_object(lemma)
    if not key:
        return None
    sentences = corpus_seed.sentences_for_object(
        key, scene=scene, level=level, limit=4,
    )
    if scene and not sentences:
        sentences = corpus_seed.sentences_for_object(key, level=level, limit=4)
    anchor = _noun_sentence(sentences)
    if anchor is None:
        return None
    en = str(anchor.get('sentence_en') or '').strip()
    zh = str(anchor.get('sentence_cn') or '').strip()
    pattern = str(anchor.get('pattern') or '').strip()
    phrases = corpus_seed.phrases_for(key, scene=scene, limit=1)
    phrase = ''
    if phrases:
        phrase = str(phrases[0].get('phrase') or '').strip()
        phrase_cn = str(phrases[0].get('cn') or '').strip()
        if phrase_cn:
            phrase = f'{phrase}（{phrase_cn}）' if phrase else phrase_cn
    why = ' · '.join(part for part in (pattern, phrase) if part)

    questions: list[dict[str, str]] = []
    cloze = _cloze(en, key)
    if cloze is not None:
        questions.append({
            'step': 'start',
            'en': cloze[0],
            'answer': cloze[1],
            'zh': zh,
        })
    questions.append({
        'step': 'stuck',
        'en': f'Say: {en}',
        'answer': en,
        'zh': zh,
    })
    for row in sentences:
        if row is anchor:
            continue
        extra = str(row.get('sentence_en') or '').strip()
        extra_zh = str(row.get('sentence_cn') or '').strip()
        extra_cloze = _cloze(extra, key)
        if extra_cloze is None:
            continue
        questions.append({
            'step': 'ok',
            'en': extra_cloze[0],
            'answer': extra_cloze[1],
            'zh': extra_zh,
        })
        break

    grammar = corpus_seed.grammar_for_patterns([pattern] if pattern else [])
    return {
        'lemma': key,
        'gloss': zh,
        'why': why,
        'example': en,
        'follow_read': en,
        'questions': questions,
        'grammar_name': str(grammar[0].get('name') or '') if grammar else '',
        'source': 'corpus',
    }


def scripts_for_lemmas(
    lemmas: list[str],
    *,
    scene: str | None = None,
    level: str | None = None,
    limit: int = 3,
) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    for raw in lemmas:
        key = corpus_seed.normalize_object(raw)
        if not key or key in seen:
            continue
        seen.add(key)
        script = script_for_lemma(key, scene=scene, level=level)
        if script is None:
            continue
        out.append(script)
        if len(out) >= limit:
            break
    return out
