"""调用 DeepSeek 把试卷文本拆成结构化题目（供 CLI 与服务端共用）。

密钥只从环境变量读：DEEPSEEK_API_KEY / DEEPSEEK_BASE_URL。
"""

from __future__ import annotations

import os

import exam_prompts


def chat(system: str, user: str, model: str = 'deepseek-chat', timeout: float = 120.0) -> str:
    key = os.getenv('DEEPSEEK_API_KEY', '').strip()
    if not key:
        raise RuntimeError('缺少 DEEPSEEK_API_KEY')
    base = os.getenv('DEEPSEEK_BASE_URL', 'https://api.deepseek.com').rstrip('/')
    import httpx

    response = httpx.post(
        f'{base}/chat/completions',
        headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
        json={
            'model': model,
            'messages': [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': user},
            ],
            'temperature': 0.2,
        },
        timeout=timeout,
    )
    response.raise_for_status()
    return response.json()['choices'][0]['message']['content']


def decompose_text(
    text: str,
    answers: str = '',
    model: str = 'deepseek-chat',
    max_chars: int = 24_000,
) -> tuple[list[dict], list[str]]:
    """单次拆卷；超长文本截断并显式提示，不静默丢题。"""
    issues: list[str] = []
    payload = text
    if len(payload) > max_chars:
        payload = payload[:max_chars]
        issues.append(f'text_truncated:{max_chars}')
    name = 'decompose_with_answers' if answers.strip() else 'decompose_english_paper'
    prompt = exam_prompts.compose_prompt(name, text=payload, answers=answers)
    raw = chat(prompt['system'], prompt['user'], model=model)
    parsed = exam_prompts.extract_json(raw)
    if parsed is None:
        return [], issues + ['model_output_not_json']
    items, normalize_issues = exam_prompts.normalize_questions(parsed)
    return items, issues + normalize_issues
