#!/usr/bin/env python3
"""校验语料库 / 题型库种子数据。

用法：
  python tools/corpus/validate_seeds.py
  python tools/corpus/validate_seeds.py --json
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[2]
if str(_ROOT / 'shared') not in sys.path:
    sys.path.insert(0, str(_ROOT / 'shared'))

import corpus_seed
import exam_seed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description='种子数据校验')
    parser.add_argument('--json', action='store_true', help='输出 JSON')
    args = parser.parse_args(argv)

    report = corpus_seed.validate_seeds()
    gaps = exam_seed.point_gaps(5)
    payload = {
        'files': report,
        'question_coverage': exam_seed.coverage(),
        'question_gaps': gaps,
    }

    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        for name, info in report.items():
            mark = 'OK' if not info['errors'] else f"ERR {len(info['errors'])}"
            print(f"{name:<16} {info['rows']:>4} 行  {mark}")
            for issue in info['errors'][:10]:
                print(f"    - {issue}")
        print(f"\n题目覆盖考点 {len(payload['question_coverage'])} 个，"
              f"不足 5 题的考点 {len(gaps)} 个")
        if gaps:
            print('  缺口:', ', '.join(f'{k}({v})' for k, v in gaps.items()))

    return 1 if any(info['errors'] for info in report.values()) else 0


if __name__ == '__main__':
    raise SystemExit(main())
