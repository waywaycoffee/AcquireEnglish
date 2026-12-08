#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
重建「修仙」第 9-15 / 24-30 章的词分配，保证：
- 第 1-8 章完全按已交稿（drafts/*.ch0X.md 的标注词）冻结，一个词都不动
- 第 16-23 章 = 对应第 1-8 章的同一批词（间隔 15 章）
- 其余词只在 9-15 / 24-30 之间重新分块，每词 2 次、间隔 15 章
用法: python3 rebuild_tail.py [--dry]
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
JSON = os.path.join(HERE, 'task_gaokao.json')
HALF = 15
GENRE = '修仙'
DRY = '--dry' in sys.argv


def main():
    d = json.load(open(JSON, encoding='utf-8'))
    v = d[GENRE]
    gloss = {w['word']: (w['gloss'], w.get('topic')) for w in v['words']}

    frozen = {}
    for k in range(1, 9):
        p = os.path.join(HERE, 'drafts', f'{GENRE}.ch{k:02d}.md')
        body = open(p, encoding='utf-8').read()
        if body.startswith('#'):
            body = body.split('\n', 1)[1]
        words = [m.strip() for m in re.findall(r'【([a-z\' -]+?)\s', body)]
        assert len(words) == len(set(words)), f'ch{k} 有重复'
        missing = [w for w in words if w not in gloss]
        assert not missing, f'ch{k} 有词不在词表: {missing}'
        frozen[k] = words

    used = {w for ws in frozen.values() for w in ws}
    free = [w for w in v['words'] if w['word'] not in used]
    print('冻结', len(used), '剩余', len(free))

    def key(w):
        return (w.get('topic') or 'zz', w['word'])

    free.sort(key=key)
    blocks = [[] for _ in range(7)]
    # 按语义场连续切块：同一 topic 的词尽量留在同一章，能写成同一场戏
    per = len(free) // 7
    rest = len(free) - per * 7
    idx = 0
    for i in range(7):
        n = per + (1 if i < rest else 0)
        blocks[i] = free[idx:idx + n]
        idx += n
    sizes = [len(b) for b in blocks]
    print('9-15 各块', sizes)

    chapters = {}
    for k in range(1, 31):
        chapters[k] = []
    for k, ws in frozen.items():
        for w in ws:
            chapters[k].append(w)
            chapters[k + HALF].append(w)
    for i, b in enumerate(blocks):
        ch = 9 + i
        for w in b:
            chapters[ch].append(w['word'])
            chapters[ch + HALF].append(w['word'])

    for w in v['words']:
        cs = [k for k in range(1, 31) if w['word'] in chapters[k]]
        assert len(cs) == 2 and cs[1] - cs[0] == HALF, (w['word'], cs)
        w['chapters'] = cs

    for c in v['chapter_list']:
        c['words'] = [{'word': w, 'gloss': gloss[w][0], 'topic': gloss[w][1]} for w in chapters[c['ch']]]
        c['topic'] = 'nature'
    v['per_ch'] = [len(c['words']) for c in v['chapter_list']]
    v['words_per_book'] = len(v['words'])
    print('per_ch', v['per_ch'], '合计', sum(v['per_ch']))

    total_marks = sum(v['per_ch'])
    assert total_marks == 2 * len(v['words'])
    if DRY:
        print('--dry 未写回')
        return
    json.dump(d, open(JSON, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print('已写回')


if __name__ == '__main__':
    main()
