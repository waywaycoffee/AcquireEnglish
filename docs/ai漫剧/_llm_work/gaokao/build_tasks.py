# -*- coding: utf-8 -*-
"""把清洗后的词表切成 8 本中篇，各自排章：每词 2 次，间隔 15 章，每章约 29 个标注"""
import csv, json, os, math, collections
HERE = os.path.dirname(os.path.abspath(__file__))
rows = list(csv.DictReader(open(os.path.join(HERE, 'gaokao_clean.csv'), encoding='utf-8')))
by = collections.defaultdict(list)
for r in rows: by[r['genre']].append(r)

CH = 30          # 每本 30 章
HALF = CH // 2   # 15
out = {}
for g, ws in by.items():
    ws.sort(key=lambda r: (r['topic'], r['word']))
    n = len(ws)
    # 均衡分成 HALF 个块
    base, extra = divmod(n, HALF)
    blocks, idx = [], 0
    for k in range(HALF):
        size = base + (1 if k < extra else 0)
        blocks.append(ws[idx:idx+size]); idx += size
    def is_abs(r):
        return r['gloss'].endswith('的') or r['gloss'].endswith('地')
    # 抽象词均衡：抽象词过多的块，与抽象词过少的块交换
    for _ in range(200):
        score = [(sum(1 for r in blocks[k] if is_abs(r)), k) for k in range(HALF)]
        hi = max(score); lo = min(score)
        if hi[0] - lo[0] <= 3: break
        a = next((r for r in blocks[hi[1]] if is_abs(r)), None)
        b = next((r for r in blocks[lo[1]] if not is_abs(r)), None)
        if not a or not b: break
        blocks[hi[1]].remove(a); blocks[hi[1]].append(b)
        blocks[lo[1]].remove(b); blocks[lo[1]].append(a)
    chapters = [[] for _ in range(CH)]
    slots = {}
    for k, blk in enumerate(blocks):
        chapters[k] = blk
        chapters[k+HALF] = blk
        for r in blk:
            slots[r['word']] = {'word': r['word'], 'gloss': r['gloss'],
                                'chapters': [k+1, k+HALF+1], 'topic': r['topic']}
    out[g] = {
        'book': g, 'chapters': CH, 'words_per_book': n,
        'words': [slots[r['word']] for r in ws],
        'chapter_list': [{'ch': i+1, 'topic': (chapters[i][0]['topic'] if chapters[i] else 'other'),
                          'words': [{'word': r['word'], 'gloss': r['gloss']} for r in chapters[i]]}
                         for i in range(CH)],
        'per_ch': [len(c) for c in chapters],
    }
json.dump(out, open(os.path.join(HERE, 'task_gaokao.json'), 'w'), ensure_ascii=False, indent=1)
tot = 0
for g, v in out.items():
    tot += v['chapters']
    print('%-6s 词%d 章%d 每章%d-%d 字约%.1f万' % (g, v['words_per_book'], v['chapters'], min(v['per_ch']), max(v['per_ch']), v['chapters']*1450/10000))
print('合计 %d 章 %.1f 万字' % (tot, tot*1450/10000))
