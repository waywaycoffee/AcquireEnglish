"""语料库种子数据测试：校验、归一化、查询。"""

from __future__ import annotations

import corpus_seed


def test_all_seed_files_load_and_validate_clean():
    report = corpus_seed.validate_seeds()
    assert set(report) == set(corpus_seed.SEED_FILES)
    for name, info in report.items():
        assert info['rows'] > 0, name
        assert info['errors'] == [], f'{name}: {info["errors"]}'


def test_normalize_object_handles_plural_and_alias():
    assert corpus_seed.normalize_object('Cups') == 'cup'
    assert corpus_seed.normalize_object('mug') == 'cup'
    assert corpus_seed.normalize_object(' butterflies ') == 'butterfly'
    assert corpus_seed.normalize_object('') == ''


def test_sentences_for_object_returns_noun_and_action():
    verbs = corpus_seed.related_verbs('cup', scene='kitchen')
    assert {'drink', 'pour'} <= set(verbs)

    nouns = corpus_seed.sentences_for_object('cup', sentence_type='noun', limit=3)
    actions = corpus_seed.sentences_for_object('cup', sentence_type='action', limit=3)
    assert nouns and actions
    assert all(row['bind_object'] == 'cup' for row in nouns + actions)
    assert all(row['core_words'] for row in nouns + actions)


def test_sentences_filter_by_exam():
    rows = corpus_seed.sentences_for_object('cup', exam='kids', limit=10)
    assert rows
    assert all('kids' in row['exams'] for row in rows)


def test_unknown_object_returns_empty():
    assert corpus_seed.sentences_for_object('spaceship') == []
    assert corpus_seed.related_verbs('spaceship') == []


def test_glue_templates_fill_noun_slot():
    rows = corpus_seed.glue_templates('cup', scene='kitchen', limit=4)
    assert rows
    assert all('{noun}' not in row['filled'] for row in rows)
    assert all('cup' in row['filled'] for row in rows)


def test_grammar_points_unique_and_valid():
    points = corpus_seed.grammar_points()
    ids = [row['point_id'] for row in points]
    assert len(ids) == len(set(ids))
    assert corpus_seed.valid_point_ids() == set(ids)
    assert all(row['category'] for row in points)


def test_synonyms_and_transforms_lookup():
    synonyms = corpus_seed.synonyms_for('big', pos='adj')
    assert synonyms and synonyms[0]['advanced_word'] == 'large'

    transforms = corpus_seed.transforms_for(target_cefr='B2')
    assert transforms
    assert all('{' in row['advanced_pattern'] or row['advanced_pattern'] for row in transforms)


def test_stats_totals():
    counts = corpus_seed.stats()
    assert counts['sentences'] >= 15
    assert counts['object_verb'] >= 12
    assert sum(counts.values()) >= 80
