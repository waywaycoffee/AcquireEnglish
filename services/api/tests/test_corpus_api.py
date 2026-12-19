"""语料库 / 题型库路由测试（直接调端点函数 + 路由注册检查）。"""

from app.main import app
from app.routers.corpus import (
    RetrieveIn,
    SourceRefIn,
    corpus_glue_templates,
    corpus_lesson,
    corpus_retrieve,
    corpus_sentences,
    corpus_stats,
)
from app.routers.exam_bank import pick, question_coverage
from app.services import corpus_retrieval


def test_routes_registered():
    paths = {route.path for route in app.routes}
    assert '/api/learning/corpus/lesson' in paths
    assert '/api/learning/corpus/line' in paths
    assert '/api/learning/corpus/sentences' in paths
    assert '/api/exam/questions/pick' in paths


def test_lesson_combines_verbs_and_sentences():
    data = corpus_lesson(object='cup', scene='kitchen', exam=None)
    assert data['verbs']
    assert data['noun_sentences']
    assert data['action_sentences']
    assert data['glue_templates']
    texts = [row['sentence_en'] for row in data['noun_sentences']]
    assert any('cup' in text.lower() for text in texts)


def test_sentences_missing_object_contract():
    data = corpus_sentences(object='ufo', limit=3)
    assert data['items'] == []
    assert data['missing'] is True


def test_glue_templates_endpoint_fills_slot():
    data = corpus_glue_templates(noun='bottle', scene='kitchen', limit=3)
    assert data['items']
    assert all('{noun}' not in item['filled'] for item in data['items'])


def test_stats_endpoint_counts():
    data = corpus_stats()
    assert data['total'] > 50
    assert set(data['counts']) >= {'sentences', 'object_verb', 'grammar_points'}


def test_pick_endpoint_returns_groups():
    data = pick(point_id='reading.detail', count=3)
    assert data['ok'] is True
    assert data['groups']
    assert any(group['passage'] for group in data['groups'])


def test_coverage_endpoint_reports_gaps():
    data = question_coverage(min_per_point=2)
    assert data['counts']
    assert isinstance(data['gaps'], dict)


def test_retrieve_route_registered():
    paths = {route.path for route in app.routes}
    assert '/api/learning/corpus/retrieve' in paths


def test_retrieve_photo_hit_combines_pack():
    body = RetrieveIn(
        material_type='photo',
        bind_object='cup',
        scene='kitchen',
        source_ref=SourceRefIn(kind='photo', pointer='cam'),
    )
    data = corpus_retrieve(body)
    assert data['ok'] is True
    assert data['matched'] is True
    assert data['fallback'] == 'seed'
    assert data['anchor']['object'] == 'cup'
    assert data['anchor']['material_type'] == 'photo'
    assert data['sentences']
    assert data['verbs']
    assert data['glue_templates']
    assert data['source_ref']['kind'] == 'photo'
    assert data['source_ref']['pointer'] == 'cam'
    # 句式转换按命中句 pattern 挂载；词元属性从 core_words 聚合。
    assert data['transforms']
    assert all('advanced_pattern' in row for row in data['transforms'])
    assert data['word_meta']['word'] == 'cup'
    assert data['word_meta']['pos'] == 'noun'
    assert data['word_meta']['cefr'] == 'A1'


def test_retrieve_atoms_fallback_anchor():
    body = RetrieveIn(material_type='reading', atoms=['cup'], excerpt='This is a cup.')
    data = corpus_retrieve(body)
    assert data['anchor']['object'] == 'cup'
    assert data['matched'] is True


def test_retrieve_unknown_object_degrades_to_none():
    body = RetrieveIn(material_type='reading', bind_object='ufo')
    data = corpus_retrieve(body)
    assert data['matched'] is False
    assert data['fallback'] == 'none'
    assert data['sentences'] == []
    assert data['verbs'] == []
    assert data['transforms'] == []
    assert data['word_meta'] == {}


def test_retrieve_video_examples_from_photo_seed():
    body = RetrieveIn(material_type='photo', bind_object='cat')
    data = corpus_retrieve(body)
    assert data['video_examples']
    example = data['video_examples'][0]
    assert example['source'] == 'volka'
    assert example['media']
    assert isinstance(example['start'], float)
    assert example['en']


def test_retrieve_video_example_bbc_outdoor_noun():
    body = RetrieveIn(material_type='photo', bind_object='butterfly')
    data = corpus_retrieve(body)
    assert data['video_examples']
    assert data['video_examples'][0]['source'] == 'bbc'


def test_compact_pack_exposes_video_examples():
    body = RetrieveIn(material_type='photo', bind_object='cat')
    data = corpus_retrieve(body)
    packed = corpus_retrieval.compact_pack(data)
    assert 'video_examples' in packed
    assert packed['video_examples'] == data['video_examples']


def test_video_related_shares_scene_and_excludes_anchor():
    body = RetrieveIn(material_type='photo', bind_object='cat')
    data = corpus_retrieve(body)
    related_tags = [row['item_tag'] for row in data['video_related']]
    assert 'cat' not in related_tags
    assert 'dog' in related_tags
    assert all('media' in row and 'start' in row for row in data['video_related'])


def test_retrieve_exposes_phrases_and_compact_pack():
    body = RetrieveIn(material_type='photo', bind_object='cup', scene='kitchen')
    data = corpus_retrieve(body)
    assert data['phrases']
    assert all('phrase' in row and 'cn' in row for row in data['phrases'])
    packed = corpus_retrieval.compact_pack(data)
    assert packed['phrases'] == data['phrases']


def test_retrieve_grammar_points_linked_by_pattern():
    body = RetrieveIn(material_type='reading', bind_object='cup')
    data = corpus_retrieve(body)
    assert data['grammar_points']
    point_ids = {row['point_id'] for row in data['grammar_points']}
    assert 'tense.present_simple' in point_ids
    sample = data['grammar_points'][0]
    assert sample['name'] and sample['cefr'] and sample['description']
    packed = corpus_retrieval.compact_pack(data)
    assert packed['grammar_points'] == data['grammar_points']


def test_retrieve_unknown_object_has_no_phrases_or_grammar():
    body = RetrieveIn(material_type='reading', bind_object='ufo')
    data = corpus_retrieve(body)
    assert data['phrases'] == []
    assert data['grammar_points'] == []


def test_related_clips_require_scene_and_unique_non_anchor_words(monkeypatch):
    from types import SimpleNamespace

    def clip(word, topic, aliases=()):
        return SimpleNamespace(
            item_tag=word, aliases=aliases, topic=topic, tags=('word_atlas',),
            to_dict=lambda: {'item_tag': word},
        )

    rows = [
        clip('cat', 'pets'), clip('kitten', 'pets', ('cat',)),
        clip('abroad', 'travel'), clip('dog', 'pets'), clip('dog', 'pets'),
        clip('kitty', 'pets', ('kitten',)),
    ]
    monkeypatch.setattr(corpus_retrieval.photo_learning_corpus, 'get_corpus', lambda: rows)
    assert corpus_retrieval._video_related('cat', scene='', limit=5) == [{'item_tag': 'dog'}]
