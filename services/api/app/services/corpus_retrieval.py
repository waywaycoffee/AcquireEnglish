"""统一语料检索服务：各模块只填 FocusContext，由本服务编排取件。

检索顺序（对齐 ``unified-companion-corpus-contract.md`` §5.1）：

1. 锚点：``bind_object`` 优先，其次 ``atoms`` 首个词；``excerpt`` 仅作上下文。
2. 查 seed 语料：梯度句、绑定动词、胶水模板、近义词。
3. 场景未命中时去掉 ``scene`` 做一次跨场景降级。
4. KP 侧车 / LLM 兜底不在本服务内：无命中时 ``matched=False``，由调用方决定是否兜底。

当前数据源为 ``shared/data/seeds/*.jsonl``；MySQL 主库落地后只替换取数实现，
返回结构不变。
"""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any


def _shared_dir() -> Path:
    for base in Path(__file__).resolve().parents:
        candidate = base / 'shared' / 'corpus_seed.py'
        if candidate.is_file():
            return base / 'shared'
    return Path(__file__).resolve().parents[4] / 'shared'


_SHARED = _shared_dir()
if str(_SHARED) not in sys.path:
    sys.path.insert(0, str(_SHARED))

import corpus_seed  # noqa: E402

# 允许的素材类型（合同 §3）。未知类型不报错，按通用上下文处理。
MATERIAL_TYPES = frozenset({
    'photo', 'episode', 'reading', 'tapbook', 'vocab', 'exam',
})


def _pick_object(context: dict[str, Any]) -> str:
    raw = str(context.get('bind_object') or '').strip()
    if raw:
        return corpus_seed.normalize_object(raw)
    atoms = context.get('atoms') or []
    for atom in atoms:
        token = str(atom or '').strip()
        if token:
            return corpus_seed.normalize_object(token)
    return ''


def _scene(context: dict[str, Any]) -> str:
    return str(context.get('scene') or '').strip().lower()


def _limit(value: Any, default: int, cap: int) -> int:
    try:
        n = int(value)
        return max(1, min(cap, n))
    except (TypeError, ValueError):
        return default


def compact_pack(pack: dict[str, Any]) -> dict[str, Any]:
    """裁掉 excerpt/passage 等大字段，只留卡片展示所需的语料包。"""
    return {
        'matched': pack.get('matched'),
        'anchor': pack.get('anchor'),
        'sentences': pack.get('sentences'),
        'verbs': pack.get('verbs'),
        'glue_templates': pack.get('glue_templates'),
        'synonyms': pack.get('synonyms'),
        'transforms': pack.get('transforms'),
        'word_meta': pack.get('word_meta'),
    }


def _word_meta_from_sentences(sentences: list[dict[str, Any]], obj: str) -> dict[str, Any]:
    """从例句 core_words 聚合锚点词元属性（词性 / 级别 / 考纲）；找不到返回空。"""
    for sentence in sentences:
        for word in sentence.get('core_words') or []:
            token = corpus_seed.normalize_object(str(word.get('word') or ''))
            if token == obj:
                return {
                    'word': word.get('word'),
                    'pos': word.get('pos'),
                    'cefr': word.get('cefr'),
                    'exams': word.get('exams') or [],
                }
    return {}


def _transforms_for_sentences(sentences: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """按命中句子的 pattern 挂句式转换；去重后返回。"""
    patterns = {
        str(row.get('pattern') or '').strip()
        for row in sentences
        if str(row.get('pattern') or '').strip()
    }
    out: list[dict[str, Any]] = []
    seen: set[tuple[str, str]] = set()
    for pattern in patterns:
        for row in corpus_seed.transforms_for(base_pattern=pattern):
            key = (str(row.get('base_pattern') or ''), str(row.get('advanced_pattern') or ''))
            if key in seen:
                continue
            seen.add(key)
            out.append(dict(row))
    return out


def retrieve(context: dict[str, Any]) -> dict[str, Any]:
    """按 FocusContext 检索语料，返回统一内容包。

    返回字段：
    - ``ok``：检索流程完成（不等于命中语料）。
    - ``matched``：是否取到至少一条句 / 动词 / 模板。
    - ``anchor``：归一后的对象、场景、素材类型。
    - ``sentences``：梯度句（含 ``sentence_type`` / ``cefr_level`` / ``core_words``）。
    - ``verbs``：对象绑定动词。
    - ``glue_templates``：填好词槽的胶水模板。
    - ``synonyms``：锚点词近义词。
    - ``source_ref``：原样回传的可溯源指针。
    - ``fallback``：``seed`` 表示命中种子语料，``none`` 表示未命中需调用方兜底。
    """
    material_type = str(context.get('material_type') or '').strip() or 'reading'
    level = str(context.get('level') or context.get('cefr') or '').strip() or None
    exam = str(context.get('exam') or '').strip() or None

    obj = _pick_object(context)
    scene = _scene(context)

    sentences: list[dict[str, Any]] = []
    verbs: list[str] = []
    templates: list[dict[str, Any]] = []
    synonyms: list[dict[str, Any]] = []

    if obj:
        sentences = corpus_seed.sentences_for_object(
            obj, scene=scene or None, exam=exam, level=level, limit=6,
        )
        verbs = corpus_seed.related_verbs(obj, scene=scene or None)
        templates = corpus_seed.glue_templates(
            obj, scene=scene or None, limit=4,
        )
        synonyms = corpus_seed.synonyms_for(obj)

        # 跨场景降级：场景过滤后专属句 / 动词全空时，去掉场景再取一次。
        if scene and not sentences and not verbs:
            sentences = corpus_seed.sentences_for_object(
                obj, exam=exam, level=level, limit=6,
            )
            verbs = corpus_seed.related_verbs(obj)
            templates = corpus_seed.glue_templates(obj, limit=4)

    # 句子 / 绑定动词是对象专属语料；胶水模板为通用槽模板，未知对象也能填充，
    # 不计入"命中锚点"，只作为脚手架随包返回。
    matched = bool(sentences or verbs)

    transforms = _transforms_for_sentences(sentences)
    word_meta = _word_meta_from_sentences(sentences, obj)

    source_ref = context.get('source_ref') or {}
    if not isinstance(source_ref, dict):
        source_ref = {}

    return {
        'ok': True,
        'matched': matched,
        'fallback': 'seed' if matched else 'none',
        'anchor': {
            'object': obj,
            'scene': scene or None,
            'material_type': material_type,
        },
        'sentences': sentences,
        'verbs': verbs,
        'glue_templates': templates,
        'synonyms': synonyms,
        'transforms': transforms,
        'word_meta': word_meta,
        'source_ref': {
            'kind': str(source_ref.get('kind') or material_type),
            'pointer': str(source_ref.get('pointer') or ''),
        },
        'excerpt': str(context.get('excerpt') or '').strip(),
        'passage': str(context.get('passage') or '').strip(),
    }
