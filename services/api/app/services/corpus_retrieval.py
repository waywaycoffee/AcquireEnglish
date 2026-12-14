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

import re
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

import companion_pack  # noqa: E402
import corpus_seed  # noqa: E402
import photo_learning_corpus  # noqa: E402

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
        'phrases': pack.get('phrases'),
        'transforms': pack.get('transforms'),
        'word_meta': pack.get('word_meta'),
        'grammar_points': pack.get('grammar_points'),
        'video_examples': pack.get('video_examples'),
        'video_related': pack.get('video_related'),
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


def _scene_tokens(scene: str) -> set[str]:
    return {token for token in re.split(r'[^a-z0-9]+', (scene or '').lower()) if token}


def _video_examples(
    obj: str,
    scene: str,
    level: str | None,
    limit: int = 3,
) -> list[dict[str, Any]]:
    """从拍照/视频专用种子取锚点词例句（bbc / bob / volka / other）。

    场景仅作软排序：命中标签/话题与场景词有交集的排前，不命中也保留主词条目；
    ``media / start`` 用于回跳原片时间点；other 为无原剧素材的自制基础例句，media 留空。
    """
    target = photo_learning_corpus.normalize_word(obj)
    if not target:
        return []
    rows = photo_learning_corpus.get_corpus()
    scene_tokens = _scene_tokens(scene)
    level_key = photo_learning_corpus.normalize_level(level)
    gathered: list[dict[str, Any]] = []
    for row in rows:
        names = {row.item_tag, *row.aliases}
        if target not in names:
            continue
        d = row.to_dict()
        d['match'] = 'exact' if row.level == level_key else 'level_shift'
        d['scene_score'] = len((set(row.tags) | {row.topic}) & scene_tokens)
        gathered.append(d)
    gathered.sort(key=lambda d: (-d['scene_score'], d['level']))
    for d in gathered:
        d.pop('scene_score', None)
    return gathered[:limit]


def _video_related(
    obj: str,
    scene: str,
    limit: int = 2,
) -> list[dict[str, Any]]:
    """同场景相邻词：按主词条目的 topic/tags 画像，带出其他同组词条。

    只取共享标签或同话题的条目；主词及其别名不重复出现。场景词交集作为加分项。
    """
    target = photo_learning_corpus.normalize_word(obj)
    if not target:
        return []
    rows = photo_learning_corpus.get_corpus()
    main_names: set[str] = set()
    profile_tags: set[str] = set()
    profile_topics: set[str] = set()
    for row in rows:
        names = {row.item_tag, *row.aliases}
        if target in names:
            main_names |= names
            profile_tags |= set(row.tags)
            profile_topics.add(row.topic)
    if not profile_tags and not profile_topics:
        return []

    scene_tokens = _scene_tokens(scene)
    out: list[dict[str, Any]] = []
    for row in rows:
        if main_names.intersection((row.item_tag, *row.aliases)):
            continue
        # Provenance alone is not a scene. Otherwise all atlas words tie
        # with specific beginner pairs and alphabetical order wins.
        shared_tags = (set(row.tags) & profile_tags) - {'word_atlas'}
        same_topic = bool(row.topic) and row.topic in profile_topics
        if not shared_tags and not same_topic:
            continue
        d = row.to_dict()
        d['scene_score'] = len(shared_tags) + (1 if same_topic else 0)
        d['scene_score'] += len((set(row.tags) | {row.topic}) & scene_tokens)
        out.append(d)
    out.sort(key=lambda d: (-d['scene_score'], d['item_tag']))
    unique: dict[str, dict[str, Any]] = {}
    for d in out:
        d.pop('scene_score', None)
        unique.setdefault(d['item_tag'], d)
    return list(unique.values())[:limit]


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
    phrases: list[dict[str, Any]] = []

    if obj:
        sentences = corpus_seed.sentences_for_object(
            obj, scene=scene or None, exam=exam, level=level, limit=6,
        )
        verbs = corpus_seed.related_verbs(obj, scene=scene or None)
        templates = corpus_seed.glue_templates(
            obj, scene=scene or None, limit=4,
        )
        synonyms = corpus_seed.synonyms_for(obj)
        phrases = corpus_seed.phrases_for(obj, scene=scene or None, limit=4)

        # 跨场景降级：场景过滤后专属句 / 动词全空时，去掉场景再取一次。
        if scene and not sentences and not verbs:
            sentences = corpus_seed.sentences_for_object(
                obj, exam=exam, level=level, limit=6,
            )
            verbs = corpus_seed.related_verbs(obj)
            templates = corpus_seed.glue_templates(obj, limit=4)
            phrases = corpus_seed.phrases_for(obj, limit=4)

    # 句子 / 绑定动词是对象专属语料；胶水模板为通用槽模板，未知对象也能填充，
    # 不计入"命中锚点"，只作为脚手架随包返回。视频例句来自专用种子，单独一层旁挂。
    video_examples = _video_examples(obj, scene=scene or '', level=level)
    video_related = _video_related(obj, scene=scene or '', limit=2)

    matched = bool(sentences or verbs or video_examples)

    transforms = _transforms_for_sentences(sentences)
    word_meta = _word_meta_from_sentences(sentences, obj)

    sentence_patterns = {
        str(row.get('pattern') or '').strip() for row in sentences
        if str(row.get('pattern') or '').strip()
    }
    grammar = corpus_seed.grammar_for_patterns(sentence_patterns)

    source_ref = context.get('source_ref') or {}
    if not isinstance(source_ref, dict):
        source_ref = {}

    lemmas: list[str] = []
    if obj:
        lemmas.append(obj)
    for atom in context.get('atoms') or []:
        token = str(atom or '').strip()
        if token:
            lemmas.append(token)
    scripts = companion_pack.scripts_for_lemmas(
        lemmas, scene=scene or None, level=level, limit=3,
    )
    if scripts and not matched:
        matched = True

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
        'phrases': phrases,
        'transforms': transforms,
        'word_meta': word_meta,
        'grammar_points': grammar,
        'video_examples': video_examples,
        'video_related': video_related,
        'companion_scripts': scripts,
        'source_ref': {
            'kind': str(source_ref.get('kind') or material_type),
            'pointer': str(source_ref.get('pointer') or ''),
        },
        'excerpt': str(context.get('excerpt') or '').strip(),
        'passage': str(context.get('passage') or '').strip(),
    }
