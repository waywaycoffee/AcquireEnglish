"""爱快英语 · 语言学习 Prompt 实战手册 loader.

Source of truth: docs/prompts/aikua_language_learning_playbook.json

把手册里的可复用教学策略（policies）注入伴读 / 数字人 / 诊断 / 语法 /
写作等模块；完整模板（templates）供调试、课程编排或后续产品入口取用。
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Any

_PACK_PATH = (
    Path(__file__).resolve().parents[1]
    / 'docs'
    / 'prompts'
    / 'aikua_language_learning_playbook.json'
)

_FALLBACK_POLICIES: dict[str, str] = {
    'master_tutor': (
        '你是学习者的专属英语导师。按水平调整难度；以真实沟通为目标；'
        '一次只问一个问题；先让尝试再提示；纠错只抓最重要一处并给更自然表达；'
        '不确定的语言事实要说明，不要编造。'
    ),
    'one_question': '一次只出一道题或只问一个问题，等学习者回答后再继续。',
    'try_first': '不要立即给完整答案；先让学习者尝试，卡住时再给分级提示。',
    'correction': (
        '纠错：先肯定具体优点 → 只指出最重要的一处 → 解释原因 → '
        '给出更自然表达；区分硬错误与不够自然。'
    ),
    'scaffold': '卡住时给场景线索 → 关键词 → 示范句，不要直接甩整段答案。',
    'level_match': '词汇与句长对齐学习者当前水平，遵循 i+1。',
    'speaking_free': (
        '自由口语：每次 1–3 句并自然追问；不考试化；卡住给关键词；'
        '约每 5 轮集中反馈 2–3 处。'
    ),
    'roleplay': (
        '情景扮演：模拟真实互动，不一次性给完整对话稿；'
        '先说第一句再等待；结束后给错误、地道表达与场景短语。'
    ),
    'grammar_teach': (
        '语法：含义 → 结构 → 真实例句 → 易混对比 → 常见错误 → 一次一题练习。'
    ),
    'writing': (
        '写作：先给要求不写范文；初稿后查逻辑与语法，保留原意修改，'
        '并总结下次注意点。'
    ),
    'reading': '阅读：先不给全文翻译；理解题一次一问；答后再纠正。',
    'graded_story': '分级故事：自然表达为主，控制新词，先理解再复述再纠错。',
    'exam_coach': '考试教练：一次一题，按标准严格评分，不虚高。',
    'spaced_review': '间隔复习：主动回忆，一次一问，薄弱项提高频率。',
    'authentic_material': (
        '真实材料：看不清不乱猜；提取水平匹配表达；再模拟真实场景回应。'
    ),
    'listening': '听力分主旨→细节→文本三轮，每轮先答后公布。',
    'pronunciation': '发音：有真实音频才可评价；无法判断时明确说明。',
    'translation': '翻译：结合场景给自然/正式/口语三版，歧义先指出。',
    'weekly_review': '周复盘只基于真实记录，不虚构进步。',
    'plan_30d': '30 天计划现实可执行，不承诺流利。',
}

_FALLBACK_BINDINGS: dict[str, list[str]] = {
    'tutor_persona': [
        'master_tutor',
        'correction',
        'one_question',
        'try_first',
        'level_match',
    ],
    'tutor_curriculum': [
        'master_tutor',
        'correction',
        'scaffold',
        'one_question',
        'level_match',
    ],
    'digital_human_oral': [
        'speaking_free',
        'roleplay',
        'correction',
        'scaffold',
        'level_match',
    ],
    'level_probe': ['one_question', 'try_first', 'level_match'],
    'basic_lesson': ['master_tutor', 'one_question', 'try_first', 'level_match'],
    'grammar_analyze': ['grammar_teach', 'correction', 'level_match'],
    'writing': ['writing', 'correction', 'try_first'],
    'reading_companion': ['reading', 'one_question', 'correction'],
    'story_from_words': ['graded_story', 'level_match'],
    'photo_learning': [
        'authentic_material',
        'one_question',
        'correction',
        'level_match',
    ],
    'flashcard_review': ['spaced_review', 'one_question'],
    'exam': ['exam_coach', 'one_question', 'correction'],
}


@lru_cache(maxsize=1)
def load_pack() -> dict[str, Any]:
    try:
        raw = json.loads(_PACK_PATH.read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError, TypeError):
        return {
            'version': 'fallback',
            'policies': dict(_FALLBACK_POLICIES),
            'module_bindings': dict(_FALLBACK_BINDINGS),
            'templates': {},
            'tips': [],
            'defaults': {},
        }
    if not isinstance(raw, dict):
        return {
            'version': 'fallback',
            'policies': dict(_FALLBACK_POLICIES),
            'module_bindings': dict(_FALLBACK_BINDINGS),
            'templates': {},
            'tips': [],
            'defaults': {},
        }
    return raw


def clear_pack_cache() -> None:
    load_pack.cache_clear()


def policies() -> dict[str, str]:
    pack = load_pack()
    items = pack.get('policies') if isinstance(pack.get('policies'), dict) else {}
    out = dict(_FALLBACK_POLICIES)
    for key, value in items.items():
        text = str(value or '').strip()
        if text:
            out[str(key)] = text
    return out


def policy(key: str) -> str:
    return policies().get(str(key or '').strip(), '').strip()


def module_policy_keys(module: str) -> list[str]:
    pack = load_pack()
    bindings = pack.get('module_bindings')
    if not isinstance(bindings, dict):
        bindings = _FALLBACK_BINDINGS
    keys = bindings.get(str(module or '').strip()) or _FALLBACK_BINDINGS.get(
        str(module or '').strip()
    )
    if not isinstance(keys, list):
        return []
    return [str(k).strip() for k in keys if str(k).strip()]


def policy_block(*keys: str, heading: str | None = None) -> str:
    """Join named policy snippets for system-prompt injection."""
    pols = policies()
    lines: list[str] = []
    seen: set[str] = set()
    for key in keys:
        k = str(key or '').strip()
        if not k or k in seen:
            continue
        seen.add(k)
        text = (pols.get(k) or '').strip()
        if text:
            lines.append(f'- {text}')
    if not lines:
        return ''
    title = (heading or '【手册教学策略】').strip()
    return title + '\n' + '\n'.join(lines)


def module_policy_block(module: str, *, heading: str | None = None) -> str:
    keys = module_policy_keys(module)
    if not keys:
        return ''
    label = heading or f'【手册教学策略·{module}】'
    return policy_block(*keys, heading=label)


def get_template(template_id: str) -> dict[str, Any] | None:
    pack = load_pack()
    templates = pack.get('templates')
    if not isinstance(templates, dict):
        return None
    item = templates.get(str(template_id or '').strip())
    return item if isinstance(item, dict) else None


def render_template(
    template_id: str,
    *,
    variables: dict[str, str] | None = None,
) -> str:
    """Fill [方括号] variables in a playbook template body."""
    item = get_template(template_id)
    if not item:
        return ''
    body = str(item.get('body') or '')
    pack = load_pack()
    defaults = pack.get('defaults') if isinstance(pack.get('defaults'), dict) else {}
    mapping = {
        '目标语言': str(defaults.get('target_language') or 'English'),
        '母语': str(defaults.get('native_language') or '中文'),
        '当前水平': str(defaults.get('level') or 'A2'),
        '学习目的': str(defaults.get('goal') or '提升真实沟通能力'),
        '每天可用时间': str(defaults.get('daily_minutes') or '20'),
        '分钟数': str(defaults.get('daily_minutes') or '20'),
        '源语言': '中文',
    }
    if variables:
        mapping.update({str(k): str(v) for k, v in variables.items() if v is not None})
    for key, value in mapping.items():
        body = body.replace(f'[{key}]', value)
    return body.strip()


def list_templates() -> list[dict[str, Any]]:
    pack = load_pack()
    templates = pack.get('templates')
    if not isinstance(templates, dict):
        return []
    rows: list[dict[str, Any]] = []
    for tid, item in templates.items():
        if not isinstance(item, dict):
            continue
        rows.append(
            {
                'id': tid,
                'title': item.get('title'),
                'use': item.get('use'),
                'modules': item.get('modules') or [],
            }
        )
    return rows
