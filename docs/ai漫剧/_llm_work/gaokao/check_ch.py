#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""单章自检：词表覆盖 / 重复 / 每段标注数 / 汉字数。
用法: python3 check_ch.py 修仙 2
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
d = json.load(open(os.path.join(HERE, 'task_gaokao.json'), encoding='utf-8'))

genre, ch = sys.argv[1], int(sys.argv[2])
want = None
for c in d[genre]['chapter_list']:
    if c['ch'] == ch:
        want = [w['word'] for w in c['words']]
        break
assert want, 'chapter not found'

path = os.path.join(HERE, 'drafts', f'{genre}.ch{ch:02d}.md')
txt = open(path, encoding='utf-8').read()
body = txt.split('\n', 1)[1] if txt.startswith('#') else txt

marks = re.findall(r'【([a-z\' -]+?)\s', body.lower())
from collections import Counter
cnt = Counter(m.strip() for m in marks)
missing = [w for w in want if w not in cnt]
extra = [w for w in cnt if w not in want]
dup = [f'{w}x{c}' for w, c in cnt.items() if c > 1]

han = len(re.findall(r'[\u4e00-\u9fff]', body))
paras = [p for p in body.split('\n') if p.strip()]
over = []
for i, p in enumerate(paras, 1):
    n = len(re.findall(r'【', p))
    if n > 2:
        over.append(f'第{i}段 {n}个')

print(f'{genre} ch{ch}  标注 {len(marks)}/{len(want)}  汉字 {han}  段 {len(paras)}')
print('缺词:', missing or '无')
print('多余:', extra or '无')
print('重复:', dup or '无')
print('超2标注段:', over or '无')
print('字数/标注:', round(han / max(len(marks), 1), 1))
