import json
from pathlib import Path

from aikua_photo_learning import (
    LEGAL_EMOTIONS,
    clear_photo_pack_cache,
    compose_photo_coach_prompt,
    emotion_for,
    list_levels,
    list_sources,
    load_photo_pack,
    normalize_level,
    normalize_source,
    normalize_words,
    parse_photo_output,
)
import photo_learning_corpus as corpus

PACK_PATH = Path(__file__).resolve().parents[1] / 'docs' / 'prompts' / 'aikua_photo_learning_prompts.json'


def test_pack_is_valid_json_and_has_three_sources():
    data = json.loads(PACK_PATH.read_text(encoding='utf-8'))
    assert set(data['sources']) == {'bbc', 'bob', 'volka'}
    for key in ('bbc', 'bob', 'volka'):
        assert data['sources'][key]['label'].strip()
        assert data['sources'][key]['style'].strip()
    assert data['default_source'] in data['sources']


def test_normalize_source_and_level():
    assert normalize_source('BBC') == 'bbc'
    assert normalize_source('Bob in Canadian') == 'bbc'  # 未知字符串回退默认源
    assert normalize_source('bob-in-canadian') == 'bob'
    assert normalize_source('volcano') == 'volka'
    assert normalize_level('入门') == '入门'
    assert normalize_level('A1') == '入门'
    assert normalize_level('雅思') == '雅思'
    assert normalize_level('随便') == '初中'


def test_compose_prompt_switches_style_per_source():
    bbc = compose_photo_coach_prompt(source='bbc', level='初中', words=['butterfly'])
    bob = compose_photo_coach_prompt(source='bob', level='入门', words=['apple', 'bottle'])
    volka = compose_photo_coach_prompt(source='volka', level='入门', words=['cat'])
    assert 'BBC' in bbc and 'butterfly' in bbc
    assert 'Bob in Canadian' in bob and 'apple' in bob
    assert 'Volka' in volka
    for text in (bbc, bob, volka):
        assert '{source_label}' not in text
        assert 'EN / ZH / ASK' in text or 'EN' in text


def test_normalize_words_caps_and_dedupes():
    assert normalize_words('apple, Apple, bottle') == ['apple', 'bottle']
    assert len(normalize_words(['a', 'b', 'c', 'd', 'e'])) <= 4
    assert normalize_words(None) == []


def test_parse_photo_output_with_markers_and_emotion():
    raw = """```text
【表情：微笑】
EN: Look, a butterfly. It's flying slowly.
ZH: 看，一只蝴蝶，它飞得很慢。
ASK: What colour is the butterfly?
```"""
    out = parse_photo_output(raw)
    assert out['parsed'] is True
    assert out['en'].startswith('Look, a butterfly')
    assert out['zh'].startswith('看')
    assert out['ask'].endswith('?')
    assert out['emotion'] in LEGAL_EMOTIONS
    assert '【表情' not in out['en']


def test_parse_photo_output_handles_bold_and_cjk_colon():
    raw = """**EN：** This is a red apple.
**ZH：** 这是一个红苹果。
**ASK：** Do you like apples?"""
    out = parse_photo_output(raw)
    assert out['en'] == 'This is a red apple.'
    assert out['zh'] == '这是一个红苹果。'
    assert out['ask'] == 'Do you like apples?'


def test_parse_photo_output_without_markers_falls_back_to_english_line():
    out = parse_photo_output('看，一只猫。\nI see a cat. It is small.')
    assert out['en'] == 'I see a cat. It is small.'
    assert out['emotion'] == '平静'


def test_emotion_for_intents():
    assert emotion_for('答对') == '点头'
    assert emotion_for('等待回答') == '认真倾听'
    assert emotion_for('不存在的意图') == '平静'


def test_list_sources_and_levels():
    sources = list_sources()
    assert [s['key'] for s in sources] == ['bbc', 'bob', 'volka', 'other']
    levels = list_levels()
    assert {row['name'] for row in levels} == {'入门', '初中', '高中', '雅思'}


def test_pack_falls_back_when_json_missing(monkeypatch, tmp_path):
    import aikua_photo_learning as module

    monkeypatch.setattr(module, '_PACK_PATH', tmp_path / 'missing.json')
    clear_photo_pack_cache()
    pack = load_photo_pack()
    assert pack['version'] == '1.0.0'
    assert compose_photo_coach_prompt(source='bbc', words=['cup']).strip()
    clear_photo_pack_cache()


def test_seed_corpus_rows_are_valid():
    rows = corpus.load_corpus()
    assert len(rows) >= 20
    for row in rows:
        assert row.source in corpus.SOURCE_KEYS
        assert row.item_tag == corpus.normalize_word(row.item_tag)
        assert row.level in corpus.LEVEL_ORDER
        assert row.en and row.en[0].isupper()
        assert row.ask.endswith('?')


def test_corpus_lookup_plural_alias_and_cross_source():
    hit = corpus.lookup('butterflies', source='bbc', level='初中')
    assert hit and hit['item_tag'] == 'butterfly' and hit['origin'] == 'corpus'
    cat = corpus.lookup('kitten', source='volka', level='a1')
    assert cat and cat['item_tag'] == 'cat'
    assert corpus.lookup('qxvzznotaword', source='bbc') is None
    assert corpus.lookup('', source='bbc') is None
    library = corpus.lookup('library', source='bbc', level='a1')
    assert library and library['source'] == 'atlas' and library['match'] == 'cross_source'


def test_lookup_respects_source_when_cross_source_disabled():
    hit = corpus.lookup('ball', source='volka', level='a1', allow_cross_source=False)
    assert hit and hit['source'] == 'volka'
    miss = corpus.lookup('butterfly', source='volka', level='a1', allow_cross_source=False)
    assert miss is None


def test_lookup_many_splits_hits_and_misses():
    hits, misses = corpus.lookup_many(['cat', 'dog', 'qxvzznotaword'], source='volka', level='a1')
    assert {row['item_tag'] for row in hits} == {'cat', 'dog'}
    assert misses == ['qxvzznotaword']


def test_corpus_stats():
    stats = corpus.stats()
    assert stats['rows'] >= 7000
    assert stats['by_source']['atlas'] >= 7000
    assert set(stats['by_source']) == {'bbc', 'bob', 'volka', 'other', 'atlas'}
    assert sum(stats['by_source'].values()) == stats['rows']


def test_build_row_rejects_rows_without_sentence_or_tag():
    assert corpus.build_row({'en': '', 'item_tag': 'cat'}) is None
    assert corpus.build_row({'en': 'I see a cat.', 'item_tag': ''}) is None
    row = corpus.build_row({'en': 'I see a cat.', 'item_tag': 'Cats'})
    assert row is not None and row.item_tag == 'cat'
