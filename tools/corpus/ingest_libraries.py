#!/usr/bin/env python3
"""把已在仓库里的词书、语法例句、口语跟读句和公版试读句灌进语料库。

主库查询按 bind_object 取句，所以每条都要有一个英文锚点。
语法俱乐部只收 chapters/*.json 里已经抽好的英文例句，不收录章节正文。

写出：
  shared/data/seeds/corpus_sentences.imported.jsonl
  shared/data/seeds/object_verb.imported.jsonl
  shared/data/seeds/grammar_points.imported.jsonl
  shared/data/seeds/text_sources.seed.jsonl
  shared/data/photo_learning_corpus.imported.jsonl
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHARED = ROOT / 'shared'
sys.path.insert(0, str(SHARED))

from corpus_seed import normalize_object  # noqa: E402
from photo_learning_corpus import normalize_word  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bilingual_extra import BBC_LINES, EXTRA_GRAMMAR, GRAMMAR_ZH, PD_LINES  # noqa: E402
from oral_lines import GENERATED, KNOWN_ZH  # noqa: E402

SEED_DIR = SHARED / 'data' / 'seeds'
ATLAS_DIR = ROOT / 'services' / 'api' / 'data' / 'syllabus'
GRAMMAR_DIR = ROOT / 'services' / 'api' / 'data' / 'grammar_club'
ORAL_PATH = ROOT / 'tools' / 'oral_core_9000' / 'manifest.json'
ORAL_SUBS = ROOT / 'tools' / 'oral_core_9000' / 'subs'
READING_DIR = ROOT / 'tools' / 'reading_samples'
EBOOK_ROOT = ROOT / 'tmp' / 'reading-ebooks-ingest'
RAZ_LINES = Path(__file__).resolve().parent / 'raz_lines.jsonl'
YOUTUBE_LINES = Path(__file__).resolve().parent / 'youtube_lines.jsonl'
EBOOK_ZH_DIR = Path(__file__).resolve().parent
PHOTO_SEED = SHARED / 'data' / 'photo_learning_corpus.seed.jsonl'
BBC_SRT = ROOT / 'tools' / 'photo_learning' / 'samples' / 'bbc_sample.srt'
YT_CACHE = ROOT / 'tools' / 'word_clips' / 'cache' / 'samples'

WORD_RE = re.compile(r"[A-Za-z']+")
SENTENCE_SPLIT = re.compile(r'(?<=[.?!])\s+')

STOP = frozenset({
    'a', 'an', 'the', 'and', 'or', 'but', 'if', 'as', 'at', 'by', 'for', 'from',
    'in', 'into', 'of', 'on', 'onto', 'to', 'with', 'without', 'about', 'over',
    'under', 'after', 'before', 'between', 'through', 'during', 'than', 'then',
    'this', 'that', 'these', 'those', 'it', 'its', 'he', 'she', 'they', 'we',
    'you', 'i', 'me', 'my', 'your', 'his', 'her', 'their', 'our', 'them', 'him',
    'is', 'are', 'was', 'were', 'be', 'been', 'being', 'am', 'do', 'does', 'did',
    'have', 'has', 'had', 'can', 'could', 'will', 'would', 'shall', 'should',
    'may', 'might', 'must', 'not', 'no', 'yes', 'so', 'very', 'just', 'also',
    'there', 'here', 'when', 'where', 'what', 'which', 'who', 'whom', 'whose',
    'how', 'why', 'all', 'some', 'any', 'each', 'every', 'other', 'another',
    'such', 'own', 'same', 'too', 'only', 'even', 'still', 'back', 'up', 'down',
    'out', 'off', 'again', 'once', 'well', 'much', 'many', 'more', 'most',
})

BASE_VERBS = frozenset({
    'drink', 'pour', 'fill', 'boil', 'fry', 'break', 'cook', 'cut', 'slice',
    'wash', 'sit', 'lie', 'clean', 'move', 'turn', 'switch', 'buy', 'eat',
    'weigh', 'open', 'carry', 'push', 'return', 'climb', 'plant', 'water',
    'rest', 'look', 'see', 'watch', 'hear', 'hold', 'take', 'give', 'make',
    'get', 'go', 'come', 'run', 'walk', 'play', 'read', 'write', 'draw',
    'build', 'spend', 'teach', 'win', 'find', 'use', 'keep', 'leave', 'bring',
    'start', 'stop', 'help', 'show', 'call', 'try', 'ask', 'tell', 'say',
    'know', 'think', 'want', 'need', 'like', 'love', 'live', 'work', 'study',
    'learn', 'grow', 'fall', 'feel', 'become', 'seem', 'put', 'pick', 'wear',
    'meet', 'visit', 'travel', 'drive', 'ride', 'fly', 'swim', 'catch', 'throw',
    'kick', 'hit', 'touch', 'smell', 'taste', 'cook', 'bake', 'mix', 'stir',
    'close', 'lock', 'unlock', 'paint', 'fix', 'mend', 'borrow', 'lend',
    'send', 'pay', 'cost', 'sell', 'choose', 'change', 'wait', 'follow',
    'cross', 'enter', 'reach', 'arrive', 'pass', 'drop', 'lift', 'pull',
    'cover', 'hang', 'fold', 'pack', 'unpack', 'share', 'save', 'lose',
    'count', 'measure', 'check', 'point', 'smile', 'laugh', 'cry', 'sleep',
    'wake', 'stand', 'jump', 'dance', 'sing', 'cook',
})

FINITE = re.compile(
    r'\b(?:am|is|are|was|were|be|been|being|have|has|had|do|does|did|'
    r'can|could|will|would|shall|should|may|might|must|'
    r'looks?|seems?|feels?|becomes?|died|killed|made|make|takes?|took|'
    r'goes|went|comes?|came|sees?|saw|says?|said|gets?|got|gives?|gave|'
    r'finds?|found|knows?|knew|thinks?|thought|wants?|needs?|uses?|used|'
    r'keeps?|kept|lets?|puts?|tells?|told|asks?|asked|shows?|showed|'
    r'calls?|called|tries|tried|leaves|left|brings?|brought|begins?|began|'
    r'runs?|ran|writes?|wrote|reads?|holds?|held|sits?|sat|stands?|stood|'
    r'opens?|opened|closes?|closed|eats?|ate|drinks?|drank|buys?|bought|'
    r'helps?|helped|lives?|lived|loves?|loved|likes?|liked|works?|worked|'
    r'plays?|played|studies|studied|learns?|learned|teaches|taught|'
    r'walks?|walked|talks?|talked|moves?|moved|turns?|turned|grows?|grew|'
    r'falls?|fell|breaks?|broke|speaks?|spoke|hears?|heard|watches?|watched|'
    r'starts?|started|stops?|stopped|happens?|happened)\b',
    re.IGNORECASE,
)


def exams_for(cefr: str, words: int) -> list[str]:
    table = {
        'PreA1': ['KET', 'kids'],
        'A1': ['KET', '中考'],
        'A2': ['KET', '中考', 'PET'],
        'B1': ['PET', '中考', '高考'],
        'B2': ['FCE', '高考', '雅思'],
        'C1': ['雅思', '托福'],
        'C2': ['雅思', '托福'],
    }
    exams = list(table.get(cefr, ['PET']))
    if cefr in {'PreA1', 'A1'} and words <= 6 and 'kids' not in exams:
        exams.append('kids')
    if cefr == 'A1' and words <= 6:
        exams = ['kids', *exams]
    # unique, stable
    seen: list[str] = []
    for item in exams:
        if item not in seen:
            seen.append(item)
    return seen


def tokens(text: str) -> list[str]:
    return WORD_RE.findall(text)


def lemma(token: str) -> str:
    word = token.lower()
    if word in BASE_VERBS:
        return word
    if word.endswith('ies') and word[:-3] + 'y' in BASE_VERBS:
        return word[:-3] + 'y'
    if word.endswith('es') and word[:-2] in BASE_VERBS:
        return word[:-2]
    if word.endswith('s') and word[:-1] in BASE_VERBS:
        return word[:-1]
    if word.endswith('ing') and word[:-3] in BASE_VERBS:
        return word[:-3]
    if word.endswith('ing') and word[:-3] + 'e' in BASE_VERBS:
        return word[:-3] + 'e'
    if word.endswith('ed') and word[:-2] in BASE_VERBS:
        return word[:-2]
    if word.endswith('ed') and word[:-1] in BASE_VERBS:
        return word[:-1]
    if word.endswith('d') and word[:-1] in BASE_VERBS:
        return word[:-1]
    return ''


def verbs_in(text: str) -> list[str]:
    found: list[str] = []
    for token in tokens(text):
        base = lemma(token)
        if base and base not in found:
            found.append(base)
        if len(found) == 3:
            break
    return found


def sentence_type(text: str, head: str) -> str:
    verbs = [verb for verb in verbs_in(text) if verb not in {'be', 'seem', 'look'}]
    if head in BASE_VERBS or verbs:
        return 'action'
    return 'noun'


def anchor_from_text(text: str, lexicon: set[str]) -> str:
    words = [normalize_object(token) for token in tokens(text)]
    for token in reversed(words):
        if token in lexicon and token not in STOP:
            return token
    for token in reversed(words):
        if len(token) > 2 and token not in STOP:
            return token
    return ''


def row_for(
    *,
    sentence_en: str,
    sentence_cn: str,
    bind: str,
    cefr: str,
    scene: str,
    source_key: str,
    source_title: str,
    source_ref: str,
    quality_status: str,
) -> dict | None:
    sentence_en = ' '.join(sentence_en.split())
    if not sentence_en or not bind:
        return None
    cefr = cefr if cefr in {'PreA1', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'} else 'A2'
    word_count = len(tokens(sentence_en))
    kind = sentence_type(sentence_en, bind)
    pos = 'verb' if bind in BASE_VERBS else 'noun'
    exams = exams_for(cefr, word_count)
    core = [{'word': bind, 'pos': pos, 'cefr': cefr, 'exams': exams}]
    for verb in verbs_in(sentence_en):
        if verb == bind:
            continue
        core.append({'word': verb, 'pos': 'verb', 'cefr': cefr, 'exams': exams})
        if len(core) == 4:
            break
    return {
        'sentence_en': sentence_en,
        'sentence_cn': sentence_cn.strip(),
        'scene_tags': [scene or 'general'],
        'cefr_level': cefr,
        'exams': exams,
        'core_words': core,
        'sentence_type': kind,
        'bind_object': bind,
        'source_key': source_key,
        'source_title': source_title,
        'source_ref': source_ref,
        'quality_status': quality_status,
    }


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding='utf-8'))


def dump_jsonl(path: Path, rows: list[dict], comment: str) -> None:
    lines = [comment]
    for row in rows:
        lines.append(json.dumps(row, ensure_ascii=False, separators=(',', ':')))
    path.write_text('\n'.join(lines) + '\n', encoding='utf-8')


def existing_sentences() -> set[str]:
    seen: set[str] = set()
    for path in (SEED_DIR / 'corpus_sentences.seed.jsonl',):
        if not path.is_file():
            continue
        for line in path.read_text(encoding='utf-8').splitlines():
            line = line.strip()
            if not line or line.startswith('//') or line.startswith('#'):
                continue
            try:
                item = json.loads(line)
            except json.JSONDecodeError:
                continue
            text = str(item.get('sentence_en') or item.get('en') or '').strip().lower()
            if text:
                seen.add(text)
    return seen


def atlas_entries() -> list[dict]:
    rows: list[dict] = []
    for name in (
        'word_atlas_a1.json', 'word_atlas_a2.json', 'word_atlas_b1.json',
        'word_atlas_b2.json', 'word_atlas_c1.json', 'word_atlas_c2.json',
    ):
        data = load_json(ATLAS_DIR / name)
        for word in data.get('words') or []:
            if isinstance(word, dict):
                word = dict(word)
                word['_file'] = name
                rows.append(word)
    return rows


def grammar_examples() -> list[tuple[int, str, str]]:
    found: list[tuple[int, str, str]] = []

    def walk(node: object, chapter: int, section: str) -> None:
        if isinstance(node, dict):
            chapter = int(node.get('chapter') or chapter or 0)
            section = str(node.get('id') or section)
            for example in node.get('examples') or []:
                if isinstance(example, dict):
                    text = str(example.get('sentenceEn') or '').strip()
                    if text:
                        found.append((chapter, section, text))
            for value in node.values():
                if isinstance(value, (dict, list)):
                    walk(value, chapter, section)
        elif isinstance(node, list):
            for item in node:
                walk(item, chapter, section)

    for path in sorted(GRAMMAR_DIR.joinpath('chapters').glob('*.json')):
        walk(load_json(path), 0, path.stem)
    return found


BOILER = re.compile(
    r'copyright|all rights reserved|permission|free\s*kids\s*books|amazon|'
    r'https?://|www\.|e-?mail|isbn|paperback|publisher|legal notice|this book',
    re.I,
)


def usable_sentence(sentence: str) -> bool:
    words = tokens(sentence)
    if not (6 <= len(words) <= 22):
        return False
    if sentence.count('(') != sentence.count(')'):
        return False
    if sentence.count('"') % 2:
        return False
    if not FINITE.search(sentence):
        return False
    return bool(sentence[:1].isupper())


def reading_sentences() -> list[tuple[str, str, str]]:
    return [(filename, en, zh) for filename, en, zh in PD_LINES]


def ebook_sentences() -> list[tuple[str, str, str, str]]:
    """(source_key, title, ref, sentence) from already downloaded authorized books."""
    found: list[tuple[str, str, str, str]] = []
    if not EBOOK_ROOT.is_dir():
        return found
    for series in sorted(path for path in EBOOK_ROOT.iterdir() if path.is_dir()):
        for book in sorted(series.glob('*/book.txt')):
            meta_path = book.with_name('meta.json')
            meta = load_json(meta_path) if meta_path.is_file() else {}
            title = str(meta.get('display_title') or meta.get('title') or book.parent.name)
            kept = 0
            text = book.read_text(encoding='utf-8', errors='ignore').replace('\n', ' ')
            for part in SENTENCE_SPLIT.split(text):
                sentence = ' '.join(part.split()).strip(' “”"')
                if not usable_sentence(sentence) or BOILER.search(sentence):
                    continue
                if re.search(r'Level \d|\d{2}-\d{2}-\d{4}', sentence):
                    continue
                if sentence[-1] not in '.?!':
                    sentence += '.'
                ref = str(book.relative_to(ROOT)).replace('\\', '/')
                found.append((f'reading_{series.name}', title, ref, sentence))
                kept += 1
                if kept >= 8:
                    break
    return found


def ebook_zh_map() -> dict[str, str]:
    found: dict[str, str] = {}
    paths = sorted(EBOOK_ZH_DIR.glob('_ebook_zh_*.json'))
    combined = EBOOK_ZH_DIR / 'ebook_zh.json'
    if combined.is_file():
        paths.append(combined)
    for path in paths:
        try:
            rows = json.loads(path.read_text(encoding='utf-8-sig'))
        except json.JSONDecodeError:
            continue
        if isinstance(rows, dict):
            for en, zh in rows.items():
                if str(zh).strip():
                    found[' '.join(str(en).split())] = str(zh).strip()
            continue
        if not isinstance(rows, list):
            continue
        for row in rows:
            if not isinstance(row, dict):
                continue
            en = ' '.join(str(row.get('en') or '').split())
            zh = str(row.get('zh') or '').strip()
            if en and zh:
                found[en] = zh
    return found


def raz_cefr(level: str) -> str:
    key = level.strip().upper()
    if key in {'AA', 'A', 'B', 'C'}:
        return 'A1'
    if key in {'D', 'E', 'F', 'G'}:
        return 'A2'
    if key in {'H', 'I', 'J', 'K', 'L', 'M'}:
        return 'B1'
    return 'B2'


def youtube_lines() -> list[dict]:
    if not YOUTUBE_LINES.is_file():
        return []
    rows: list[dict] = []
    for line in YOUTUBE_LINES.read_text(encoding='utf-8-sig').splitlines():
        line = line.strip()
        if line.startswith('{'):
            rows.append(json.loads(line))
    return rows


def raz_sentences() -> list[dict]:
    if not RAZ_LINES.is_file():
        return []
    rows: list[dict] = []
    for line in RAZ_LINES.read_text(encoding='utf-8-sig').splitlines():
        line = line.strip()
        if line.startswith('{'):
            rows.append(json.loads(line))
    return rows


def srt_english_cues(path: Path) -> list[str]:
    if not path.is_file():
        return []
    text = path.read_text(encoding='utf-8', errors='ignore')
    cues: list[str] = []
    for block in re.split(r'\n\s*\n', text.strip()):
        lines = [line.strip() for line in block.splitlines() if line.strip()]
        if lines and lines[0].isdigit():
            lines = lines[1:]
        lines = [line for line in lines if '-->' not in line]
        cue = ' '.join(lines).strip()
        words = re.findall(r"[A-Za-z']+", cue)
        if len(words) >= 3:
            cues.append(cue)
    return cues


def zh_for(sentence: str) -> str:
    key = ' '.join(sentence.split())
    return KNOWN_ZH.get(key) or GRAMMAR_ZH.get(key) or ''


def photo_row(entry: dict, tag: str, index: int) -> dict | None:
    en = ' '.join(str(entry.get('example') or '').split())
    if not en or not en[:1].isupper() or not tag:
        return None
    cefr = str(entry.get('cefr') or 'A2').lower()
    level = {'prea1': 'a1', 'a1': 'a1', 'a2': 'a2', 'b1': 'b1', 'b2': 'b2', 'c1': 'b2', 'c2': 'b2'}.get(cefr, 'a2')
    topic = str(entry.get('topic') or 'general')
    slug = re.sub(r'[^a-z0-9]+', '-', tag).strip('-') or f'w{index}'
    return {
        'id': f'atlas-{level}-{slug}-{index}',
        'source': 'atlas',
        'item_tag': tag,
        'aliases': [],
        'level': level,
        'topic': topic,
        'en': en,
        'zh': str(entry.get('exampleZh') or '').strip(),
        'ask': f'Can you say something about {tag}?',
        'media': '情景插画词书',
        'start': 0,
        'tags': [topic, 'word_atlas'],
    }


def main() -> None:
    seen = existing_sentences()
    atlas = atlas_entries()
    lexicon = {normalize_object(str(item.get('word') or '')) for item in atlas}
    lexicon.discard('')

    sentences: list[dict] = []
    photos: list[dict] = []
    verb_rows: list[dict] = []
    verb_keys: set[tuple[str, str]] = set()
    for line in (SEED_DIR / 'object_verb.seed.jsonl').read_text(encoding='utf-8').splitlines():
        if not line.strip():
            continue
        item = json.loads(line)
        verb_keys.add((str(item.get('scene')), normalize_object(str(item.get('object_noun')))))

    def add_sentence(row: dict | None) -> None:
        if row is None:
            return
        key = row['sentence_en'].strip().lower()
        if key in seen:
            return
        seen.add(key)
        sentences.append(row)

    for index, entry in enumerate(atlas):
        head = normalize_object(str(entry.get('word') or ''))
        photo_tag = normalize_word(str(entry.get('word') or ''))
        example = str(entry.get('example') or '').strip()
        add_sentence(row_for(
            sentence_en=example,
            sentence_cn=str(entry.get('exampleZh') or ''),
            bind=head,
            cefr=str(entry.get('cefr') or 'A2'),
            scene=str(entry.get('topic') or 'general'),
            source_key='word_atlas',
            source_title='情景插画词书',
            source_ref=f"{entry.get('_file')}#{entry.get('word')}",
            quality_status='reviewed',
        ))
        photo = photo_row(entry, photo_tag, index)
        if photo is not None:
            photos.append(photo)
        scene = str(entry.get('topic') or 'general')
        verb_key = (scene, head)
        verbs = [verb for verb in verbs_in(example) if verb != head][:3]
        if head and head not in BASE_VERBS and verbs and verb_key not in verb_keys:
            verb_keys.add(verb_key)
            cefr = str(entry.get('cefr') or 'A2')
            if cefr not in {'PreA1', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'}:
                cefr = 'A2'
            verb_rows.append({
                'scene': scene,
                'object_noun': head,
                'related_verbs': verbs,
                'cefr_level': cefr,
                'status': 'draft',
                'source_key': 'word_atlas',
            })

    for chapter, section, text in grammar_examples():
        if not FINITE.search(text):
            continue
        words = tokens(text)
        if not (4 <= len(words) <= 32):
            continue
        sentence = text if text[-1] in '.?!' else f'{text}.'
        cefr = 'B1' if chapter <= 10 else 'B2'
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=zh_for(sentence),
            bind=anchor_from_text(sentence, lexicon),
            cefr=cefr,
            scene='classroom',
            source_key='grammar_club',
            source_title='语法俱乐部例句',
            source_ref=f'Chapter{chapter:02d}.md#{section}',
            quality_status='draft',
        ))

    for chapter, sentence, chinese in EXTRA_GRAMMAR:
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=chinese,
            bind=anchor_from_text(sentence, lexicon),
            cefr='B1' if chapter <= 15 else 'B2',
            scene='classroom',
            source_key='grammar_club',
            source_title='语法俱乐部例句',
            source_ref=f'Chapter{chapter:02d}.md#ai-generated',
            quality_status='draft',
        ))

    if ORAL_PATH.is_file():
        oral = load_json(ORAL_PATH)
        for lesson in oral.get('lessons') or []:
            number = int(lesson.get('lesson_no') or 0)
            page = int(lesson.get('page') or number)
            cues = srt_english_cues(ORAL_SUBS / f'{page:02d}' / 'en.srt')
            if cues:
                pairs = [(cue, zh_for(cue)) for cue in cues]
                ref = f'BV1CS4y1v7sQ#lesson-{number}/en.srt'
            else:
                pairs = GENERATED.get(number, [])
                ref = f'BV1CS4y1v7sQ#lesson-{number}/title-only-srt'
            for sentence, chinese in pairs:
                add_sentence(row_for(
                    sentence_en=sentence,
                    sentence_cn=chinese,
                    bind=anchor_from_text(sentence, lexicon),
                    cefr='A2',
                    scene='daily',
                    source_key='oral_core_9000',
                    source_title='英语核心口语句型',
                    source_ref=ref,
                    quality_status='draft',
                ))

    for filename, sentence, chinese in reading_sentences():
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=chinese,
            bind=anchor_from_text(sentence, lexicon),
            cefr='B2',
            scene='reading',
            source_key='reading_pd',
            source_title='公版阅读试读',
            source_ref=filename,
            quality_status='draft',
        ))

    translations = ebook_zh_map()
    for source_key, title, ref, sentence in ebook_sentences():
        level = 'B1'
        if source_key.endswith('onestop'):
            level = 'B2'
        elif source_key.endswith('newsinlevels'):
            level = 'A2'
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=translations.get(' '.join(sentence.split()), ''),
            bind=anchor_from_text(sentence, lexicon),
            cefr=level,
            scene='reading',
            source_key=source_key,
            source_title=title,
            source_ref=ref,
            quality_status='draft',
        ))

    for row in raz_sentences():
        sentence = str(row.get('en') or '')
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=str(row.get('zh') or ''),
            bind=anchor_from_text(sentence, lexicon),
            cefr=raz_cefr(str(row.get('raz_level') or 'A')),
            scene='reading',
            source_key='reading_raz',
            source_title=str(row.get('title') or 'RAZ'),
            source_ref=str(row.get('book_id') or ''),
            quality_status='draft',
        ))

    for row in youtube_lines():
        sentence = str(row.get('en') or '')
        chinese = str(row.get('zh') or '')
        channel = str(row.get('channel') or 'bob')
        if channel not in {'bob', 'volka'}:
            channel = 'bob'
        video_id = str(row.get('video_id') or '')
        bind = anchor_from_text(sentence, lexicon)
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=chinese,
            bind=bind,
            cefr='A2' if channel == 'volka' else 'B1',
            scene='daily',
            source_key=f'youtube_{channel}',
            source_title=str(row.get('title') or video_id),
            source_ref=f'{video_id}@{row.get("start")}',
            quality_status='draft',
        ))
        if not bind or not sentence[:1].isupper():
            continue
        photos.append({
            'id': f'{channel}-srt-{video_id}-{int(float(row.get("start") or 0) * 1000)}',
            'source': channel,
            'item_tag': normalize_word(bind),
            'aliases': [],
            'level': 'a2',
            'topic': 'daily',
            'en': sentence,
            'zh': chinese,
            'ask': f'Can you say something about the {bind}?',
            'media': video_id,
            'start': float(row.get('start') or 0),
            'tags': ['srt', channel],
        })

    for tag, sentence, chinese in BBC_LINES:
        add_sentence(row_for(
            sentence_en=sentence,
            sentence_cn=chinese,
            bind=tag,
            cefr='A1',
            scene='nature',
            source_key='photo_bbc_srt',
            source_title='BBC sample subtitle',
            source_ref='tools/photo_learning/samples/bbc_sample.srt',
            quality_status='draft',
        ))
        photos.append({
            'id': f'bbc-srt-{tag}',
            'source': 'bbc',
            'item_tag': normalize_word(tag),
            'aliases': [],
            'level': 'a1',
            'topic': 'nature',
            'en': sentence if sentence[:1].isupper() else sentence,
            'zh': chinese,
            'ask': f'Can you see the {tag}?',
            'media': 'bbc_sample.srt',
            'start': 0,
            'tags': ['srt', 'bbc'],
        })

    if PHOTO_SEED.is_file():
        for line in PHOTO_SEED.read_text(encoding='utf-8').splitlines():
            line = line.strip()
            if not line:
                continue
            item = json.loads(line)
            add_sentence(row_for(
                sentence_en=str(item.get('en') or ''),
                sentence_cn=str(item.get('zh') or ''),
                bind=normalize_object(str(item.get('item_tag') or '')),
                cefr=str(item.get('level') or 'A2').upper(),
                scene=str(item.get('topic') or 'general'),
                source_key='photo_seed',
                source_title='识物示例句',
                source_ref=str(item.get('id') or ''),
                quality_status='draft',
            ))

    hand_points = set()
    for line in (SEED_DIR / 'grammar_points.seed.jsonl').read_text(encoding='utf-8').splitlines():
        if line.strip():
            hand_points.add(json.loads(line).get('point_id'))
    points: list[dict] = []
    knowledge = load_json(GRAMMAR_DIR / 'knowledge.json')
    for item in knowledge.get('grammar_list') or []:
        point_id = str(item.get('id') or '').strip()
        if not point_id or point_id in hand_points:
            continue
        junior = item.get('level') == 'junior'
        points.append({
            'point_id': point_id,
            'name': item.get('name') or point_id,
            'category': 'grammar_club',
            'cefr': 'B1' if junior else 'B2',
            'exams': ['中考', '高考'] if junior else ['高考', '雅思'],
            'parent_id': item.get('parent_id') or 'grammar_club',
            'description': item.get('brief') or '',
            'source_key': 'grammar_club',
            'source_ref': item.get('source_ref') or '',
        })

    sources = [
        {
            'source_key': 'hand',
            'title': '手写骨架句',
            'source_type': 'ai_original',
            'license_note': 'shared/data/seeds/corpus_sentences.seed.jsonl 原 15 条，用来跑通拍照取句。',
            'risk_level': 'low',
        },
        {
            'source_key': 'word_atlas',
            'title': '情景插画词书',
            'source_type': 'ai_original',
            'license_note': 'services/api/data/syllabus/word_atlas_*.json。词库声明 CC BY 4.0，例句是词书内已有 example。',
            'license_url': '',
            'risk_level': 'low',
        },
        {
            'source_key': 'grammar_club',
            'title': '语法俱乐部例句',
            'source_type': 'adapted',
            'license_note': '第1–14、16–20、22章用本地已抽取例句；第15、21章例句为 AI 生成。不收录章节正文。',
            'license_url': 'https://github.com/llwslc/grammar-club',
            'risk_level': 'medium',
        },
        {
            'source_key': 'oral_core_9000',
            'title': '英语核心口语句型',
            'source_type': 'adapted',
            'license_note': '第1–5课来自 subs/*/en.srt 里的英文；第6–151课的字幕只有中文课名，英文跟读句按课名生成。',
            'risk_level': 'medium',
        },
        {
            'source_key': 'reading_pd',
            'title': '公版阅读试读',
            'source_type': 'authorized',
            'license_note': 'tools/reading_samples 公版试读中截出的完整短句，并配了中文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'photo_seed',
            'title': '识物示例句',
            'source_type': 'ai_original',
            'license_note': 'photo_learning_corpus.seed.jsonl 原 21 条。BBC/Bob/Volka 的 media 名是占位，不是原始字幕文件。',
            'risk_level': 'medium',
        },
        {
            'source_key': 'photo_bbc_srt',
            'title': 'BBC 样例字幕',
            'source_type': 'adapted',
            'license_note': 'tools/photo_learning/samples/bbc_sample.srt 的四句。仓库里没有更多 BBC/Bob/Volka 字幕。',
            'risk_level': 'medium',
        },
        {
            'source_key': 'reading_onestop',
            'title': 'OneStopEnglish',
            'source_type': 'authorized',
            'license_note': 'tmp/reading-ebooks-ingest/onestop，CC BY-SA 4.0。每篇最多 8 个短句。中文是学习用译文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'reading_lit2go',
            'title': 'Lit2Go',
            'source_type': 'authorized',
            'license_note': 'tmp/reading-ebooks-ingest/lit2go 公版章节，每本最多 8 个短句。中文是学习用译文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'reading_se-classics',
            'title': 'Standard Ebooks',
            'source_type': 'authorized',
            'license_note': 'tmp/reading-ebooks-ingest/se-classics 公版，每本最多 8 个短句。中文是学习用译文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'reading_freekids',
            'title': 'Free Kids Books',
            'source_type': 'authorized',
            'license_note': 'tmp/reading-ebooks-ingest/freekids，每本最多 8 个短句。中文是学习用译文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'reading_newsinlevels',
            'title': 'News in Levels',
            'source_type': 'authorized',
            'license_note': 'tmp/reading-ebooks-ingest/newsinlevels，每篇最多 8 个短句。中文是学习用译文。',
            'risk_level': 'low',
        },
        {
            'source_key': 'reading_raz',
            'title': 'RAZ 点读版',
            'source_type': 'authorized',
            'license_note': 'ECS 上已入库的 raz-*/book.json。每本最多 8 句，页内中文一并收录。网盘里其余 PDF 还没抽到这台机器。',
            'risk_level': 'low',
        },
        {
            'source_key': 'youtube_bob',
            'title': 'Bob 英文字幕',
            'source_type': 'authorized',
            'license_note': 'ECS 上已有的 Bob 英文字幕，每条最多 16 个完整句。白名单其余视频这台机器访问不了 YouTube。',
            'risk_level': 'medium',
        },
        {
            'source_key': 'youtube_volka',
            'title': 'Volka 英文字幕',
            'source_type': 'authorized',
            'license_note': 'ECS 上已有的 Volka 英文字幕，每条最多 16 个完整句。',
            'risk_level': 'medium',
        },
    ]

    dump_jsonl(SEED_DIR / 'corpus_sentences.imported.jsonl', sentences, '// generated by tools/corpus/ingest_libraries.py')
    dump_jsonl(SEED_DIR / 'object_verb.imported.jsonl', verb_rows, '// generated by tools/corpus/ingest_libraries.py')
    dump_jsonl(SEED_DIR / 'grammar_points.imported.jsonl', points, '// generated by tools/corpus/ingest_libraries.py')
    dump_jsonl(SEED_DIR / 'text_sources.seed.jsonl', sources, '// corpus text-source register')
    dump_jsonl(SHARED / 'data' / 'photo_learning_corpus.imported.jsonl', photos, '# generated by tools/corpus/ingest_libraries.py')

    from collections import Counter
    counts = Counter(row['source_key'] for row in sentences)
    print('sentences', len(sentences), dict(counts))
    print('object_verbs', len(verb_rows))
    print('grammar_points', len(points))
    print('photo', len(photos))


if __name__ == '__main__':
    main()
