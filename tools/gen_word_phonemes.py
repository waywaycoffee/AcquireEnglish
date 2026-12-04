#!/usr/bin/env python3
"""从 CMUdict 生成 App 端单词音素表。

用法：
    python3 tools/gen_word_phonemes.py \
        --dict /tmp/cmudict/cmudict.dict \
        --words apps/mobile/assets/data/vocab_test/real_words_seed.json \
        --out apps/mobile/assets/data/phoneme/word_phonemes.json

CMUdict 版权见 https://github.com/cmusphinx/cmudict（BSD 2-Clause）。
"""
import argparse
import json
import os

# ARPAbet -> 数字人可示范的音（12 个）
PHONE_MAP = {
    'TH': '/θ/', 'DH': '/ð/', 'SH': '/ʃ/', 'CH': '/tʃ/',
    'F': '/f/', 'V': '/v/',
    'L': '/l/', 'R': '/r/', 'ER': '/r/', 'W': '/w/',
    'AE': '/æ/', 'IY': '/iː/', 'UW': '/uː/',
}
# 示范价值顺序：中文里没有的音优先，其次是易混的唇齿音，最后是元音与 /w/。
PRIORITY = ['/θ/', '/ð/', '/ʃ/', '/tʃ/', '/f/', '/v/', '/r/', '/l/',
            '/æ/', '/iː/', '/uː/', '/w/']
# 这三个音太常见，只在词首或紧邻重读元音时才算候选
NEEDS_STRESS = {'/l/', '/r/', '/w/'}
VOWELS = {'AA', 'AE', 'AH', 'AO', 'AW', 'AY', 'EH', 'ER',
          'EY', 'IH', 'IY', 'OW', 'OY', 'UH', 'UW'}
MAX_HINTS = 2


def load_cmudict(path):
    table = {}
    with open(path, encoding='utf-8') as fh:
        for raw in fh:
            line = raw.split('#')[0].strip()
            if not line or line.startswith(';;;'):
                continue
            parts = line.split()
            word, phones = parts[0].lower(), parts[1:]
            table.setdefault(word, []).append(phones)
    return table


def base(phone):
    return ''.join(ch for ch in phone if not ch.isdigit())


def stress_of(phone):
    digits = [ch for ch in phone if ch.isdigit()]
    return int(digits[0]) if digits else 0


def hints_for(phones):
    """给一个发音，挑出最多 2 个最值得示范的音。"""
    present = {v for v in (PHONE_MAP.get(base(p)) for p in phones) if v}
    ordered = []
    near = set()
    for i, p in enumerate(phones):
        ph = PHONE_MAP.get(base(p))
        if ph not in NEEDS_STRESS:
            continue
        # ER 本身就是 r 化元音（bird / bird），不需要邻接条件
        if base(p) == 'ER':
            near.add(ph)
            continue
        at_head = i == 0
        prev_stressed = i > 0 and base(phones[i - 1]) in VOWELS and stress_of(phones[i - 1]) == 1
        next_stressed = (i + 1 < len(phones) and base(phones[i + 1]) in VOWELS
                         and stress_of(phones[i + 1]) == 1)
        if at_head or prev_stressed or next_stressed:
            near.add(ph)

    for ph in PRIORITY:
        if ph not in present:
            continue
        if ph in NEEDS_STRESS and ph not in near:
            continue
        if ph not in ordered:
            ordered.append(ph)
    return ordered[:MAX_HINTS]


def load_words(path):
    """支持两种词表：JSON 数组（元素是单词或 {word: ...}）、纯文本每行一词。"""
    if path.endswith('.json'):
        raw = json.load(open(path, encoding='utf-8'))
        return {(r['word'] if isinstance(r, dict) else str(r)).lower().strip()
                for r in raw}
    with open(path, encoding='utf-8') as fh:
        return {line.strip().lower() for line in fh if line.strip()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dict', default='/tmp/cmudict/cmudict.dict')
    ap.add_argument('--words',
                    default='apps/mobile/assets/data/vocab_test/real_words_seed.json')
    ap.add_argument('--out',
                    default='apps/mobile/assets/data/phoneme/word_phonemes.json')
    ap.add_argument('--merge', action='store_true',
                    help='与 --out 现有内容合并（新增语料词表时用，避免覆盖旧词）')
    args = ap.parse_args()

    cmu = load_cmudict(args.dict)
    words = sorted(load_words(args.words))

    out, missing = {}, 0
    if args.merge and os.path.exists(args.out):
        out.update(json.load(open(args.out, encoding='utf-8')))
    for word in words:
        prons = cmu.get(word)
        if not prons:
            missing += 1
            continue
        # 多个发音时：取首个提示音在 PRIORITY 里更靠前的那个（abs 取 /æ/ 而不是字母名 /iː/）
        best = None
        for pron in prons:
            hs = hints_for(pron)
            if not hs:
                continue
            if best is None:
                best = hs
                continue
            if PRIORITY.index(hs[0]) < PRIORITY.index(best[0]):
                best = hs
            elif PRIORITY.index(hs[0]) == PRIORITY.index(best[0]) and len(hs) > len(best):
                best = hs
        if not best:
            continue
        if args.merge:
            out.setdefault(word, best)  # 已有词不覆盖
        else:
            out[word] = best

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, 'w', encoding='utf-8') as fh:
        json.dump(out, fh, ensure_ascii=False, separators=(',', ':'), sort_keys=True)

    size = os.path.getsize(args.out) / 1024
    print(f'词表 {len(words)}，词典缺失 {missing}，有音素提示 {len(out)}'
          f'（{len(out) / len(words) * 100:.1f}%），文件 {size:.1f}KB')


if __name__ == '__main__':
    main()
