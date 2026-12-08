"""爱快英语 · 拍照识物伴学 prompt pack loader.

Source of truth: docs/prompts/aikua_photo_learning_prompts.json

三套素材源（bbc / bob / volka）共用同一套输出契约（EN / ZH / ASK），
风格、难度、安全边界都从 JSON 里取，代码里不写死任何一句台词。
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
    / 'aikua_photo_learning_prompts.json'
)

SOURCE_KEYS: tuple[str, ...] = ('bbc', 'bob', 'volka', 'other')

LEGAL_EMOTIONS = frozenset(
    {'平静', '微笑', '思考', '点头', '抬手示意', '轻思考', '认真倾听'}
)
DEFAULT_EMOTION = '平静'

# 【表情：微笑】/ [表情: 微笑] / （表情：微笑）都认
_EMOTION_RE = re.compile(r'[【\[(（]\s*表情[：:]\s*(.+?)\s*[】\])）]')
_LINE_RE = re.compile(
    r'^(?:\*\*)?\s*(EN|ZH|ASK)\s*(?:\*\*)?\s*[：:]\s*(?:\*\*)?\s*(.*)$',
    re.IGNORECASE,
)

MAX_WORDS = 4

_FALLBACK_SOURCES: dict[str, dict[str, Any]] = {
    'bbc': {
        'key': 'bbc',
        'label': 'BBC 自然纪录片',
        'style': '英式自然纪录片旁白：温和、短句、观察式，带一点轻科普，不用学术词。',
    },
    'bob': {
        'key': 'bob',
        'label': 'Bob in Canadian（生活口语）',
        'style': '加拿大日常口语：像邻居聊天，短句，生活化句式，不做科普。',
    },
    'volka': {
        'key': 'volka',
        'label': 'Volka（极简启蒙）',
        'style': '极简重复启蒙：3 到 6 个词超短句，固定句式，适合低龄跟读。',
    },
    'other': {
        'key': 'other',
        'label': '基础生活词（自制例句）',
        'style': '自制基础例句：无对应原剧视频，短句、生活场景，便于当场跟读联想。',
    },
}

_FALLBACK_LEVELS: dict[str, str] = {
    '入门': 'A1：3 到 6 个词，高频词，允许一句很短的中文辅助。',
    '初中': 'A1 到 A2：6 到 12 个词，可加一个简单修饰。',
    '高中': 'A2 到 B1：10 到 18 个词，可带原因或结果表达。',
    '雅思': 'B1 到 B2：12 到 22 个词，可用同义替换，保持口语。',
}

_FALLBACK_PROMPTS: dict[str, str] = {
    'coach': (
        '你是【爱快英语】拍照识物伴学向导。素材源：{source_label}。'
        '风格：{source_style} 难度：{level_rule} 物体：{words}。'
        '只围绕识别到的物体说话，一次只输出 EN / ZH / ASK 三行；'
        '英文短句可朗读适配 TTS；中文只做简短解释；ASK 提一个开放式小问题；'
        '表情标记只用：平静、微笑、思考、点头、抬手示意、轻思考、认真倾听；'
        '不判断物种毒性、可食性，不做医疗建议。'
    ),
    'coach_light': (
        '你是爱快英语拍照识物伴学向导，素材源 {source_label}，难度 {level}，'
        '物体：{words}。按 {source_style} 输出一组 EN / ZH / ASK，句子短、可朗读，'
        '只讲画面里的东西。'
    ),
    'feedback_right': (
        '孩子答对了：先给一句具体肯定，再补一个同类表达，不重复原句，不夸张夸奖。'
    ),
    'feedback_wrong': (
        '孩子读错或答错：先肯定敢开口，再一句话示范正确说法，请他跟读一遍，'
        '不要一次指出多个错误。'
    ),
    'feedback_silent': (
        '孩子没有回答：不重复追问，给更短的提示或直接给例句，让他只需跟读。'
    ),
    'follow_read': '只输出英文句子本身，不加翻译和提问，适合直接送 TTS。',
    'safety_stop': (
        '画面有安全风险：先用一句中文提醒远离，再给一句简短英文安全提示，不继续引导观察。'
    ),
}


def normalize_source(source: str | None) -> str:
    value = (source or '').strip().lower()
    aliases = {
        'bbcs': 'bbc',
        'documentary': 'bbc',
        'nature': 'bbc',
        'bob-in-canadian': 'bob',
        'bobincanadian': 'bob',
        'canadian': 'bob',
        'volka': 'volka',
        'volcano': 'volka',
    }
    value = aliases.get(value, value)
    return value if value in SOURCE_KEYS else 'bbc'


def normalize_level(level: str | None) -> str:
    value = (level or '').strip()
    if value in {'入门', '初中', '高中', '雅思'}:
        return value
    lowered = value.lower()
    if lowered in {'a1', 'beginner', 'easy', '入门'}:
        return '入门'
    if lowered in {'a2', 'b1', 'intermediate', '初中'}:
        return '初中'
    if lowered in {'高中', 'b2', 'advanced'}:
        return '高中'
    if lowered in {'ielts', '雅思'}:
        return '雅思'
    return '初中'


@lru_cache(maxsize=1)
def load_photo_pack() -> dict[str, Any]:
    try:
        data = json.loads(_PACK_PATH.read_text(encoding='utf-8'))
        if not isinstance(data, dict):
            raise ValueError('photo learning pack root must be object')
    except (OSError, ValueError, json.JSONDecodeError):
        data = {}
    sources: dict[str, dict[str, Any]] = {}
    raw_sources = data.get('sources') if isinstance(data, dict) else None
    for key in SOURCE_KEYS:
        base = dict(_FALLBACK_SOURCES[key])
        row = raw_sources.get(key) if isinstance(raw_sources, dict) else None
        if isinstance(row, dict):
            for field in ('label', 'style'):
                value = row.get(field)
                if isinstance(value, str) and value.strip():
                    base[field] = value.strip()
        sources[key] = base
    levels: dict[str, str] = dict(_FALLBACK_LEVELS)
    raw_levels = data.get('levels') if isinstance(data, dict) else None
    if isinstance(raw_levels, dict):
        for name, text in raw_levels.items():
            if isinstance(name, str) and isinstance(text, str) and text.strip():
                levels[name] = text.strip()
    prompts: dict[str, str] = dict(_FALLBACK_PROMPTS)
    raw_prompts = data.get('prompts') if isinstance(data, dict) else None
    if isinstance(raw_prompts, dict):
        for name, text in raw_prompts.items():
            if isinstance(name, str) and isinstance(text, str) and text.strip():
                prompts[name] = text.strip()
    return {
        'app_name': str(data.get('app_name') or '爱快英语·拍照识物伴学'),
        'version': str(data.get('version') or '1.0.0'),
        'default_source': normalize_source(
            str(data.get('default_source') or 'bbc')
        ),
        'default_level': normalize_level(
            str(data.get('default_level') or '初中')
        ),
        'sources': sources,
        'levels': levels,
        'commands': data.get('commands') if isinstance(data.get('commands'), dict) else {},
        'safety': data.get('safety') if isinstance(data.get('safety'), dict) else {},
        'emotions': [e for e in LEGAL_EMOTIONS],
        'emotion_hints': (
            data.get('emotion_hints')
            if isinstance(data.get('emotion_hints'), dict)
            else {}
        ),
        'prompts': prompts,
    }


def clear_photo_pack_cache() -> None:
    load_photo_pack.cache_clear()


def list_sources() -> list[dict[str, Any]]:
    pack = load_photo_pack()
    return [
        {
            'key': key,
            'label': pack['sources'][key]['label'],
            'style': pack['sources'][key]['style'],
        }
        for key in SOURCE_KEYS
    ]


def list_levels() -> list[dict[str, str]]:
    pack = load_photo_pack()
    return [{'name': name, 'rule': rule} for name, rule in pack['levels'].items()]


def normalize_words(words: str | list[str] | None) -> list[str]:
    """Accept a ['cat','dog'] list or a "cat, dog" string; cap at MAX_WORDS."""
    if words is None:
        return []
    raw = words.split(',') if isinstance(words, str) else list(words)
    out: list[str] = []
    seen: set[str] = set()
    for item in raw:
        word = str(item or '').strip()
        if not word:
            continue
        key = word.lower()
        if key in seen:
            continue
        seen.add(key)
        out.append(key)
    return out[:MAX_WORDS]


def _words_text(words: list[str]) -> str:
    return ', '.join(words) if words else '（未识别到物体，请先引导孩子看画面）'


def get_prompt(name: str) -> str:
    return load_photo_pack()['prompts'].get(name, '')


def compose_photo_coach_prompt(
    *,
    source: str | None = None,
    level: str | None = None,
    words: str | list[str] | None = None,
    light: bool = False,
) -> str:
    pack = load_photo_pack()
    source_key = normalize_source(source or pack['default_source'])
    level_name = normalize_level(level or pack['default_level'])
    word_list = normalize_words(words)
    template = get_prompt('coach_light' if light else 'coach')
    values = {
        'source_key': source_key,
        'source_label': pack['sources'][source_key]['label'],
        'source_style': pack['sources'][source_key]['style'],
        'level': level_name,
        'level_rule': pack['levels'].get(level_name, ''),
        'words': _words_text(word_list),
    }
    try:
        body = template.format(**values)
    except (KeyError, ValueError):
        body = template
    tts = (
        '英文句子必须可直接朗读，送 TTS 前会去掉表情标记；'
        '中文只做简短解释。'
    )
    playbook = ''
    try:
        from shared.aikua_playbook import module_policy_block
    except ImportError:  # pragma: no cover
        try:
            from aikua_playbook import module_policy_block  # type: ignore
        except ImportError:
            module_policy_block = None  # type: ignore
    if module_policy_block is not None:
        playbook = module_policy_block('photo_learning')
    parts = [body, tts]
    if playbook:
        parts.append(playbook)
    return '\n\n'.join(parts)


def emotion_for(intent: str) -> str:
    hints = load_photo_pack()['emotion_hints']
    value = str(hints.get(intent) or DEFAULT_EMOTION)
    return value if value in LEGAL_EMOTIONS else DEFAULT_EMOTION


def parse_photo_output(text: str) -> dict[str, Any]:
    """Parse one EN / ZH / ASK block; tolerant to fences, bullets, bold markers."""
    raw = (text or '').strip()
    raw = re.sub(r'^```[a-zA-Z]*\s*', '', raw)
    raw = re.sub(r'\s*```$', '', raw)
    emotions = [m.group(1).strip() for m in _EMOTION_RE.finditer(raw)]
    cleaned = _EMOTION_RE.sub('', raw)
    result: dict[str, Any] = {'en': '', 'zh': '', 'ask': '', 'extra': ''}
    unknown: list[str] = []
    for line in cleaned.splitlines():
        line = line.strip().lstrip('-*•').strip()
        if not line:
            continue
        match = _LINE_RE.match(line)
        if not match:
            unknown.append(line)
            continue
        key = match.group(1).upper()
        value = re.sub(r'^\*\*|\*\*$', '', match.group(2).strip()).strip()
        result[key.lower()] = value
    emotion = emotions[-1] if emotions else DEFAULT_EMOTION
    if emotion not in LEGAL_EMOTIONS:
        emotion = DEFAULT_EMOTION
    if not result['en'] and unknown:
        # No markers at all: treat first English-looking line as the sentence.
        for line in unknown:
            if re.search(r'[A-Za-z]{2,}', line) and not re.search(r'[一-鿿]', line):
                result['en'] = line
                break
    result['emotion'] = emotion
    result['extra'] = '\n'.join(unknown).strip()
    result['parsed'] = bool(result['en'])
    return result
