#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
在「同一循环」内搬动整对词，让各章标注数回到 20-29。
只搬整对（k, k+15 一起走），间隔 15 章的结构不变，已验收章节不动。
用法: python3 rebalance.py [--dry]
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
JSON = os.path.join(HERE, 'task_gaokao.json')
DRY = '--dry' in sys.argv
HALF = 15


def main():
    d = json.load(open(JSON, encoding='utf-8'))
    for genre, v in d.items():
        counts = {c['ch']: len(c['words']) for c in v['chapter_list']}
        def pair(ch):
            return ch + HALF if ch + HALF <= 30 else ch - HALF

        for _ in range(300):
            lo = min(counts, key=counts.get)
            hi = max(counts, key=counts.get)
            if counts[hi] - counts[lo] <= 2:
                break
            ch_hi = next(c for c in v['chapter_list'] if c['ch'] == hi)
            ch_lo = next(c for c in v['chapter_list'] if c['ch'] == lo)
            move = next((w for w in ch_hi['words'] if w.get('topic') == ch_lo['topic']), None)
            if move is None:
                move = ch_hi['words'][-1]
            hi2, lo2 = pair(hi), pair(lo)
            ch_hi['words'] = [w for w in ch_hi['words'] if w['word'] != move['word']]
            ch_h2 = next(c for c in v['chapter_list'] if c['ch'] == hi2)
            if any(w['word'] == move['word'] for w in ch_h2['words']):
                ch_h2['words'] = [w for w in ch_h2['words'] if w['word'] != move['word']]
                counts[hi2] -= 1
            ch_lo['words'].append(move)
            if lo2 != lo:
                ch_l2 = next(c for c in v['chapter_list'] if c['ch'] == lo2)
                ch_l2['words'].append(move)
                counts[lo2] += 1
            counts[hi] -= 1
            counts[lo] += 1
            for w in v['words']:
                if w['word'] == move['word']:
                    w['chapters'] = sorted({lo, lo2})
        v['per_ch'] = [len(c['words']) for c in v['chapter_list']]
    print('净词', sum(v['words_per_book'] for v in d.values()))
    for genre, v in d.items():
        print(genre, 'min', min(v['per_ch']), 'max', max(v['per_ch']), v['per_ch'])
    if DRY:
        print('--dry 未写回')
        return
    json.dump(d, open(JSON, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print('已写回')


if __name__ == '__main__':
    main()
