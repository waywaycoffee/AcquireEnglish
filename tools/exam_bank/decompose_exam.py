#!/usr/bin/env python3
"""试卷文本清洗 + 拆卷 + 题目校验。

示例：
  # 1. 只清洗（离线，不花钱）
  python tools/exam_bank/decompose_exam.py --input samples/ket_sample.txt \
      --clean-only --out /tmp/ket_clean.txt

  # 2. 拆卷（DeepSeek，需要 DEEPSEEK_API_KEY）
  DEEPSEEK_API_KEY=sk-xxx python tools/exam_bank/decompose_exam.py \
      --input /tmp/ket_clean.txt --decompose --out /tmp/ket_questions.jsonl \
      --exam-type KET --answers-file samples/ket_answers.txt

  # 3. 校验已有 JSONL（入库前必跑）
  python tools/exam_bank/decompose_exam.py --validate /tmp/ket_questions.jsonl

产物 JSONL 每行一道题，字段与 docs/sql/question_bank.sql 的 ik_question 对齐，
cefr_level / exam_tags 需要人工抽检后再入库。
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Any

_ROOT = Path(__file__).resolve().parents[2]
for candidate in (_ROOT / 'shared',):
    if str(candidate) not in sys.path:
        sys.path.insert(0, str(candidate))

import exam_prompts
import exam_text


def _read(path: Path) -> str:
    return path.read_text(encoding='utf-8', errors='ignore')


def _deepseek_chat(system: str, user: str, model: str, timeout: float = 90.0) -> str:
    key = os.getenv('DEEPSEEK_API_KEY', '').strip()
    if not key:
        raise SystemExit('缺少 DEEPSEEK_API_KEY；先 --clean-only，或配置后再拆卷。')
    base = os.getenv('DEEPSEEK_BASE_URL', 'https://api.deepseek.com').rstrip('/')
    import httpx  # 延迟导入：--clean-only 不依赖 httpx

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
    data = response.json()
    return data['choices'][0]['message']['content']


def decompose(text: str, answers: str = '', model: str = 'deepseek-chat') -> tuple[list[dict[str, Any]], list[str]]:
    name = 'decompose_with_answers' if answers.strip() else 'decompose_english_paper'
    prompt = exam_prompts.compose_prompt(name, text=text, answers=answers)
    raw = _deepseek_chat(prompt['system'], prompt['user'], model)
    parsed = exam_prompts.extract_json(raw)
    if parsed is None:
        return [], ['model_output_not_json']
    return exam_prompts.normalize_questions(parsed)


def write_jsonl(items: list[dict[str, Any]], out: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open('w', encoding='utf-8') as handle:
        for item in items:
            handle.write(json.dumps(item, ensure_ascii=False) + '\n')


def validate_file(path: Path) -> tuple[int, int, list[str]]:
    """返回 (通过数, 需复核数, 问题清单)。"""
    passed = 0
    review = 0
    issues: list[str] = []
    for line_no, line in enumerate(_read(path).splitlines(), start=1):
        if not line.strip():
            continue
        try:
            raw = json.loads(line)
        except json.JSONDecodeError:
            issues.append(f'line {line_no}: 不是合法 JSON')
            continue
        question, item_issues = exam_prompts.normalize_question(raw, line_no - 1)
        for issue in item_issues:
            issues.append(f'line {line_no}: {issue}')
        if question is None:
            continue
        if question['needs_review']:
            review += 1
        else:
            passed += 1
    return passed, review, issues


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description='英语试卷清洗 / 拆卷 / 校验')
    parser.add_argument('--input', type=Path, help='原始试卷文本或清洗后的文本')
    parser.add_argument('--answers-file', type=Path, default=None, help='卷末答案区文本')
    parser.add_argument('--clean-only', action='store_true', help='只做文本清洗')
    parser.add_argument('--decompose', action='store_true', help='调用 DeepSeek 拆卷')
    parser.add_argument('--validate', type=Path, default=None, help='校验 JSONL')
    parser.add_argument('--out', type=Path, default=None, help='输出文件')
    parser.add_argument('--model', default='deepseek-chat')
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    if args.validate:
        passed, review, issues = validate_file(args.validate)
        print(f'通过 {passed} 题，需复核 {review} 题，问题 {len(issues)} 条')
        for issue in issues[:30]:
            print(f'  - {issue}')
        return 0 if not issues else 1

    if not args.input or not args.input.exists():
        print('需要 --input 指向存在的试卷文本', file=sys.stderr)
        return 2

    cleaned = exam_text.clean_text(_read(args.input))

    if args.clean_only or not args.decompose:
        out = args.out or args.input.with_suffix('.clean.txt')
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(cleaned, encoding='utf-8')
        print(f'已清洗 {len(cleaned)} 字符，估算 {exam_text.count_questions(cleaned)} 题 → {out}')
        if not args.decompose:
            return 0

    answers = _read(args.answers_file) if args.answers_file and args.answers_file.exists() else ''
    items, issues = decompose(cleaned, answers, model=args.model)
    out = args.out or args.input.with_suffix('.questions.jsonl')
    write_jsonl(items, out)
    print(f'拆出 {len(items)} 题 → {out}')
    for issue in issues[:20]:
        print(f'  ! {issue}')
    return 0 if items else 1


if __name__ == '__main__':
    raise SystemExit(main())
