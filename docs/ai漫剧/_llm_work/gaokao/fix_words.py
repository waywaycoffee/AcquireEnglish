#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
对 gaokao_clean.csv / task_gaokao.json 做定点修正（不重算分章，保持已验收章节不变）。

三类修正：
1) 词条本身坏了：全库删除（缩写、元素符号、乱码释义、人名）
2) 释义错：只改 gloss，不动章节归属
3) 题材冲突：只从某个题材删除（古代设定装不下现代生活词）

用法：python3 fix_words.py          应用并写回
     python3 fix_words.py --dry    只看会改什么
"""
import csv
import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
CSV = os.path.join(HERE, 'gaokao_clean.csv')
JSON = os.path.join(HERE, 'task_gaokao.json')

# 1) 全库删除
DROP = {
    'aww',      # gloss = "average we"，网页噪声
    'melissa',  # gloss = "│蜜蜂花"，乱码 + 人名
    'jordan',   # 约旦，国名
    'morgan',   # 摩根马，人名/马名
    'phoebe',   # 福柏，人名
    'dogs',     # 错释义"瘦狗类"，且已是复数屈折
    'gig',      # 错释义"旋转物"
    # 第二批：地名 / 人名 / 语气词 / 词典噪声（修仙第 10-15 章暴露出来的）
    'berlin', 'brooklyn', 'collins', 'florida', 'gordon', 'hitler',
    'india', 'iraq', 'jacob', 'julian', 'miami', 'mrs', 'perry', 'stella',
    'kong', 'lin', 'ranger', 'troy', 'erm', 'seconds', 'footage',
    'gotcha', 'heck', 'jeez', 'heh', 'fucker', 'moron', 'lousy', 'previously',
}
# 两条字母及以下的词条，全部是词典里的缩写/元素符号条目
DROP_SHORT = True

# 2) 释义修正
FIX = {
    'natural': ('白痴', '天生的'),
    'mighty': ('有势力的人', '强大的'),
    'northern': ('北方人', '北方的'),
    'pole': ('波兰人', '杆'),
    'range': ('排', '范围'),
    'protocol': ('草案', '礼节'),
    'rough': ('粗糙的东西', '粗糙的'),
    'rush': ('匆促', '冲'),
    'gut': ('剧情', '肠子'),
    'tattoo': ('归营号', '纹身'),
    'creature': ('人', '生物'),
    'field': ('领域', '田野'),
    'flow': ('流程', '流淌'),
    'delicate': ('细致优雅的', '精致的'),
    'studied': ('有计划的', '学习过的'),
    'drama': ('剧本', '戏剧'),
    'punk': ('废物', '小混混'),
    'fool': ('愚人', '傻子'),
    'kidnapped': ('历劫孤星', '被绑架的'),
}

# 3) 题材冲突：古代设定剔除现代生活词
ANCIENT = {'修仙'}
CLASH = {'pizza', 'chocolate'}

DRY = '--dry' in sys.argv


def should_drop(word):
    if word in DROP:
        return True
    if DROP_SHORT and len(word) <= 2:
        return True
    return False


def main():
    rows = list(csv.DictReader(open(CSV, encoding='utf-8')))
    drop, fixed = [], []
    for r in rows:
        w = r['word']
        if should_drop(w) or (w in CLASH and r['genre'] in ANCIENT):
            drop.append(f"{r['genre']}/{w}({r['gloss']})")
            continue
        if w in FIX and r['gloss'] == FIX[w][0]:
            r['gloss'] = FIX[w][1]
            fixed.append(f'{w}: {FIX[w][0]} -> {FIX[w][1]}')
    kept = [r for r in rows if not (should_drop(r['word']) or (r['word'] in CLASH and r['genre'] in ANCIENT))]

    print(f'[csv] {len(rows)} -> {len(kept)}  (-{len(rows) - len(kept)})')
    print('  删除:', ' '.join(sorted(drop)))
    print('  改义:', ' '.join(fixed) or '无')

    d = json.load(open(JSON, encoding='utf-8'))
    removed = []
    for g, v in d.items():
        dl = {w['word'] for w in v['words'] if should_drop(w['word']) or (w['word'] in CLASH and g in ANCIENT)}
        if not dl:
            continue
        v['words'] = [w for w in v['words'] if w['word'] not in dl]
        for w in v['words']:
            if w['word'] in FIX and w['gloss'] == FIX[w['word']][0]:
                w['gloss'] = FIX[w['word']][1]
        for ch in v['chapter_list']:
            before = len(ch['words'])
            for w in ch['words']:
                if w['word'] in FIX and w['gloss'] == FIX[w['word']][0]:
                    w['gloss'] = FIX[w['word']][1]
            ch['words'] = [w for w in ch['words'] if w['word'] not in dl]
            if len(ch['words']) != before:
                removed.append((g, ch['ch'], before, len(ch['words'])))
        v['words_per_book'] = len(v['words'])
        v['per_ch'] = [len(ch['words']) for ch in v['chapter_list']]

    for g, ch, b, a in removed:
        print(f'[json] {g} ch{ch}: {b} -> {a}')
    tot = sum(v['words_per_book'] for v in d.values())
    print(f'[json] 净词合计 {tot}')

    if DRY:
        print('--dry，未写回')
        return
    with open(CSV, 'w', encoding='utf-8', newline='') as f:
        wr = csv.DictWriter(f, fieldnames=['word', 'gloss', 'topic', 'genre'])
        wr.writeheader()
        wr.writerows(kept)
    json.dump(d, open(JSON, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print('已写回')


if __name__ == '__main__':
    main()
