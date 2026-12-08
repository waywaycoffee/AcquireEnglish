#!/usr/bin/env python3
"""把纪录片 / 生活口语 / 启蒙视频字幕提炼成拍照识物语料（JSONL）。

示例：
  # 离线模式（只做清洗 + 名词打标，不调用大模型）
  python tools/photo_learning/srt_to_corpus.py \\
      --input samples/bbc_sample.srt --source bbc --media "BBC Life · S01E01" \\
      --out shared/data/photo_learning_corpus.bbc.jsonl

  # 在线模式（DeepSeek 补 item_tag / level / 中文 / 提问句）
  DEEPSEEK_API_KEY=sk-xxx python tools/photo_learning/srt_to_corpus.py \\
      --input ep01.srt ep02.srt --source bob --online --append

产物字段与 shared/photo_learning_corpus.py 的 CorpusRow 对齐，追加到
shared/data/photo_learning_corpus.seed.jsonl 即可被 /api/learning/photo-coach 检索。
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable

_ROOT = Path(__file__).resolve().parents[2]
for candidate in (_ROOT / 'shared',):
    if str(candidate) not in sys.path:
        sys.path.insert(0, str(candidate))

from photo_learning_corpus import normalize_level, normalize_source, normalize_word  # noqa: E402

_TIME_RE = re.compile(
    r'(?P<start>\d{1,2}:\d{2}:\d{2}[,.]\d{1,3})\s*-->\s*(?P<end>\d{1,2}:\d{2}:\d{2}[,.]\d{1,3})'
)
_TAG_RE = re.compile(r'<[^>]+>|\{[^}]*\}|\[[^\]]*\]|\([^)]*\)|♪+')
_SPEAKER_RE = re.compile(r'^\s*(?:-|>)?\s*(?:[A-Z][A-Z .\'-]{1,24}|[一-鿿]{2,6})\s*[:：]\s*')
_SENTENCE_SPLIT_RE = re.compile(r'(?<=[.!?])\s+')

# 只保留“看得见、拍得到”的具体名词；抽象词和画面无关的台词一律丢弃。
NOUN_HINTS: dict[str, tuple[str, ...]] = {
    'animal': (
        'cat', 'dog', 'bird', 'butterfly', 'bee', 'ant', 'spider', 'rabbit',
        'squirrel', 'duck', 'fish', 'frog', 'cow', 'horse', 'sheep', 'goat',
        'chicken', 'mouse', 'snail', 'ladybug', 'dragonfly', 'puppy', 'kitten',
    ),
    'plant': (
        'tree', 'flower', 'leaf', 'grass', 'branch', 'seed', 'fruit',
        'bush', 'garden', 'forest',
    ),
    'food': (
        'apple', 'banana', 'orange', 'grape', 'strawberry', 'tomato', 'carrot',
        'bread', 'milk', 'egg', 'rice', 'noodle', 'cake', 'watermelon', 'cookie',
    ),
    'nature': (
        'stone', 'rock', 'stream', 'river', 'lake', 'sea', 'beach', 'sand',
        'cloud', 'sky', 'rain', 'snow', 'wind', 'sun', 'moon', 'mountain', 'hill',
    ),
    'home': (
        'cup', 'bottle', 'chair', 'table', 'bed', 'door', 'window', 'lamp',
        'spoon', 'fork', 'bowl', 'plate', 'towel', 'sofa', 'couch', 'blanket',
    ),
    'school': ('book', 'pen', 'pencil', 'bag', 'desk', 'ruler', 'board', 'paper'),
    'play': ('ball', 'kite', 'bike', 'bicycle', 'toy', 'slide', 'swing', 'doll'),
    'street': (
        'bus', 'car', 'bike', 'bicycle', 'train', 'plane', 'boat', 'truck',
        'road', 'shop', 'market', 'sign', 'bridge',
    ),
    'clothing': ('shoe', 'sneaker', 'hat', 'coat', 'shirt', 'sock', 'scarf'),
}
# noun → 场景分类（nature / animal / home ...），item_tag 本身仍用具体名词。
_NOUN_CATEGORY: dict[str, str] = {
    normalize_word(word): category
    for category, words in NOUN_HINTS.items()
    for word in words
}

LEVEL_WORD_LIMITS: dict[str, tuple[int, int]] = {
    'a1': (2, 9),
    'a2': (3, 13),
    'b1': (5, 18),
    'b2': (6, 22),
}


@dataclass
class Cue:
    start: float
    end: float
    text: str


@dataclass
class Sentence:
    en: str
    start: float


def _parse_time(value: str) -> float:
    hh, mm, rest = value.replace(',', '.').split(':')
    return int(hh) * 3600 + int(mm) * 60 + float(rest)


def parse_subtitles(text: str) -> list[Cue]:
    """Parse SRT / VTT into cues. Tolerant to BOM, CRLF and missing indices."""
    cues: list[Cue] = []
    lines = (text or '').replace('\ufeff', '').splitlines()
    start: float | None = None
    buffer: list[str] = []
    for line in lines:
        stripped = line.strip()
        if stripped.upper() == 'WEBVTT':
            continue
        match = _TIME_RE.search(stripped)
        if match:
            if start is not None and buffer:
                cues.append(Cue(start=start, end=start, text=' '.join(buffer)))
            start = _parse_time(match.group('start'))
            buffer = []
            continue
        if not stripped:
            if start is not None and buffer:
                cues.append(Cue(start=start, end=start, text=' '.join(buffer)))
                start = None
                buffer = []
            continue
        if start is None:
            continue
        if stripped.isdigit():
            continue
        buffer.append(stripped)
    if start is not None and buffer:
        cues.append(Cue(start=start, end=start, text=' '.join(buffer)))
    return cues


def clean_text(text: str) -> str:
    value = _TAG_RE.sub(' ', text or '')
    value = _SPEAKER_RE.sub('', value)
    value = value.replace('’', "'").replace('“', '"').replace('”', '"')
    return re.sub(r'\s+', ' ', value).strip()


def split_sentences(cues: Iterable[Cue]) -> list[Sentence]:
    out: list[Sentence] = []
    for cue in cues:
        cleaned = clean_text(cue.text)
        if not cleaned:
            continue
        for part in _SENTENCE_SPLIT_RE.split(cleaned):
            sent = part.strip(' -')
            if not sent:
                continue
            if not re.search(r'[A-Za-z]{2,}', sent):
                continue
            if re.search(r'[一-鿿]', sent):
                continue
            out.append(Sentence(en=sent, start=cue.start))
    return out


def word_count(sentence: str) -> int:
    return len(re.findall(r"[A-Za-z][A-Za-z'-]*", sentence))


def heuristic_tag(sentence: str) -> tuple[str, str]:
    """Return ``(item_tag, category)``; item_tag is the concrete noun itself."""
    words = [normalize_word(w) for w in re.findall(r"[A-Za-z][A-Za-z'-]*", sentence)]
    for word in words:
        category = _NOUN_CATEGORY.get(word)
        if category:
            return word, category
    return '', ''


def filter_sentences(
    sentences: Iterable[Sentence],
    *,
    level: str,
    max_per_tag: int,
    forced_tag: str = '',
) -> list[tuple[str, Sentence]]:
    low, high = LEVEL_WORD_LIMITS.get(level, (3, 13))
    picked: list[tuple[str, str, Sentence]] = []
    counts: dict[str, int] = {}
    seen: set[str] = set()
    for sentence in sentences:
        count = word_count(sentence.en)
        if count < low or count > high:
            continue
        key = re.sub(r'[^a-z ]', '', sentence.en.lower()).strip()
        if not key or key in seen:
            continue
        if forced_tag:
            tag, category = forced_tag, ''
        else:
            tag, category = heuristic_tag(sentence.en)
        if not tag:
            continue
        if counts.get(tag, 0) >= max_per_tag:
            continue
        seen.add(key)
        counts[tag] = counts.get(tag, 0) + 1
        picked.append((tag, category, sentence))
    return picked


def build_row(
    tag: str,
    sentence: Sentence,
    *,
    source: str,
    level: str,
    media: str,
    zh: str = '',
    ask: str = '',
    topic: str = '',
    aliases: list[str] | None = None,
    tags: list[str] | None = None,
) -> dict[str, Any]:
    slug = re.sub(r'[^a-z0-9]+', '-', f'{source}-{tag}-{level}').strip('-')
    digest = int(hashlib.md5(sentence.en.encode('utf-8')).hexdigest()[:8], 16) % 100000
    return {
        'id': f'{slug}-{digest:05d}',
        'source': source,
        'item_tag': tag,
        'aliases': aliases or [],
        'level': level,
        'topic': topic,
        'en': sentence.en,
        'zh': zh,
        'ask': ask or f'Can you point to the {tag}?',
        'media': media,
        'start': round(sentence.start, 2),
        'tags': tags or [],
    }


_LLM_SYSTEM = (
    'You label English documentary / spoken lines for a children English photo-learning corpus. '
    'Return ONLY a JSON object, no markdown: '
    '{"item_tag":"butterfly","aliases":["butterflies"],"level":"a1","zh":"看，一只蝴蝶。",'
    '"ask":"What colour is the butterfly?","topic":"nature","keep":true}. '
    'item_tag must be ONE concrete noun that is physically visible and photographable. '
    'If the line has no such noun, set keep=false and item_tag="". '
    'level is the CEFR level of the original line: a1/a2/b1/b2. '
    'zh is a short Simplified Chinese gloss (<= 20 chars). ask is one short English question. '
    'Never invent objects that are not mentioned in the line.'
)


def llm_label(sentence: str, *, source: str) -> dict[str, Any] | None:
    key = (os.getenv('DEEPSEEK_API_KEY') or os.getenv('OPENAI_API_KEY') or '').strip()
    if not key:
        return None
    base = (os.getenv('OPENAI_BASE_URL') or os.getenv('DEEPSEEK_BASE_URL') or 'https://api.deepseek.com/v1').rstrip('/')
    model = os.getenv('DEEPSEEK_MODEL') or 'deepseek-chat'
    import httpx

    try:
        response = httpx.post(
            f'{base}/chat/completions',
            headers={'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'},
            json={
                'model': model,
                'temperature': 0,
                'messages': [
                    {'role': 'system', 'content': _LLM_SYSTEM},
                    {'role': 'user', 'content': f'source={source}\nline={sentence}'},
                ],
            },
            timeout=30.0,
        )
        if response.status_code >= 400:
            return None
        content = (response.json().get('choices') or [{}])[0].get('message', {}).get('content', '')
        text = re.sub(r'^```(?:json)?\s*|\s*```$', '', str(content).strip())
        match = re.search(r'\{[\s\S]*\}', text)
        if not match:
            return None
        data = json.loads(match.group(0))
    except Exception:
        return None
    if not isinstance(data, dict) or data.get('keep') is False:
        return None
    return data


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description='字幕 → 拍照识物语料 JSONL')
    parser.add_argument('--input', nargs='+', required=True, help='SRT / VTT / TXT 文件')
    parser.add_argument('--source', required=True, choices=['bbc', 'bob', 'volka'])
    parser.add_argument('--level', default='a2', choices=['a1', 'a2', 'b1', 'b2'])
    parser.add_argument('--media', default='', help='来源标注，如 "BBC Life · S01E01"')
    parser.add_argument('--topic', default='', help='主题标签，如 nature / daily / first words')
    parser.add_argument('--tag', default='', help='强制指定 item_tag（单物体素材用）')
    parser.add_argument('--out', required=True, help='输出 JSONL 路径')
    parser.add_argument('--append', action='store_true', help='追加而不是覆盖')
    parser.add_argument('--max-per-tag', type=int, default=3)
    parser.add_argument('--limit', type=int, default=200)
    parser.add_argument('--online', action='store_true', help='调用 DeepSeek 补标签 / 中文 / 提问')
    parser.add_argument('--dry-run', action='store_true', help='只打印统计，不写文件')
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    source = normalize_source(args.source)
    level = normalize_level(args.level)
    forced_tag = normalize_word(args.tag) if args.tag else ''
    all_rows: list[dict[str, Any]] = []
    stats = {'cues': 0, 'sentences': 0, 'kept': 0, 'dropped': 0}

    for path_str in args.input:
        path = Path(path_str)
        if not path.is_file():
            print(f'[skip] {path} 不存在', file=sys.stderr)
            continue
        text = path.read_text(encoding='utf-8', errors='replace')
        cues = parse_subtitles(text)
        sentences = split_sentences(cues)
        stats['cues'] += len(cues)
        stats['sentences'] += len(sentences)
        picked = filter_sentences(
            sentences,
            level=level,
            max_per_tag=args.max_per_tag,
            forced_tag=forced_tag,
        )
        stats['kept'] += len(picked)
        stats['dropped'] += len(sentences) - len(picked)
        for tag, category, sentence in picked[: args.limit]:
            label = llm_label(sentence.en, source=source) if args.online else None
            if label:
                tag = normalize_word(str(label.get('item_tag') or tag)) or tag
                row_level = normalize_level(str(label.get('level') or level))
                aliases = [str(x) for x in (label.get('aliases') or []) if str(x).strip()]
                label_tags = [str(x) for x in (label.get('tags') or []) if str(x).strip()]
                row = build_row(
                    tag, sentence,
                    source=source, level=row_level,
                    media=args.media or path.stem,
                    zh=str(label.get('zh') or ''),
                    ask=str(label.get('ask') or ''),
                    topic=str(label.get('topic') or args.topic or category),
                    aliases=aliases,
                    tags=label_tags or ([category] if category else []),
                )
            else:
                if args.online:
                    stats['dropped'] += 1
                    continue
                row = build_row(
                    tag, sentence,
                    source=source, level=level,
                    media=args.media or path.stem,
                    topic=args.topic or category,
                    tags=[category] if category else [],
                )
            all_rows.append(row)

    seen: set[tuple[str, str]] = set()
    unique: list[dict[str, Any]] = []
    for row in all_rows:
        key = (row['item_tag'], row['en'].lower())
        if key in seen:
            continue
        seen.add(key)
        unique.append(row)

    print(json.dumps({'source': source, 'level': level, **stats, 'rows': len(unique)}, ensure_ascii=False))
    if args.dry_run or not unique:
        return 0
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    mode = 'a' if args.append else 'w'
    with out.open(mode, encoding='utf-8') as handle:
        for row in unique:
            handle.write(json.dumps(row, ensure_ascii=False) + '\n')
    print(f'写入 {out}（{len(unique)} 行）')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
