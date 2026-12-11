import asyncio

from app.routers.photo_coach import PhotoCoachIn, PhotoCoachItemOut
from app.services.photo_coach import compose_photo_items, options


def test_options_exposes_sources_and_levels():
    data = options()
    assert {row['key'] for row in data['sources']} == {'bbc', 'bob', 'volka', 'other'}
    assert {row['name'] for row in data['levels']} == {'入门', '初中', '高中', '雅思'}
    assert data['corpus']['rows'] >= 20


def test_compose_prefers_corpus_and_reports_misses():
    result = asyncio.run(
        compose_photo_items(
            words=['cat', 'butterflies', 'zyzzxrock'],
            source='bbc',
            level='初中',
            limit=4,
            allow_llm=False,
        )
    )
    words = [item['word'] for item in result['items']]
    assert 'butterfly' in words
    assert all(item['origin'] == 'corpus' for item in result['items'])
    assert 'zyzzxrock' in result['missing']
    assert result['generated'] == []
    for item in result['items']:
        assert item['en']
        assert item['ask'].endswith('?')
        assert isinstance(item['start'], float)
        assert item['media']


def test_compose_respects_limit_and_source_style():
    result = asyncio.run(
        compose_photo_items(
            words=['apple', 'bottle', 'cup', 'chair'],
            source='bob',
            level='入门',
            limit=2,
            allow_llm=False,
        )
    )
    assert len(result['items']) == 2
    assert result['source'] == 'bob'
    assert all(item['source'] == 'bob' for item in result['items'])


def test_empty_words_returns_nothing_but_keeps_contract():
    result = asyncio.run(compose_photo_items(words=[], source='bbc', level='初中', allow_llm=False))
    assert result['items'] == []
    assert result['words'] == []
    assert result['missing'] == []


def test_model_line_needs_ai_pass_and_drops_a_sales_pitch():
    from app.services.photo_coach import local_contract_ok, review_model_item

    pitch = {
        'word': 'bottle',
        'en': 'Buy this bottle today.',
        'zh': '买这个。',
        'ask': 'Do you like it?',
    }
    assert local_contract_ok(pitch) is False

    ok = {
        'word': 'bottle',
        'en': 'This is a bottle.',
        'zh': '这是瓶子。',
        'ask': 'What color is it?',
    }

    async def approve(_item):
        return True

    reviewed = asyncio.run(review_model_item(ok, reviewer=approve))
    assert reviewed is not None
    assert reviewed['quality_status'] == 'ai_reviewed'

    async def reject(_item):
        return False

    assert asyncio.run(review_model_item(ok, reviewer=reject)) is None


def test_danger_word_uses_safety_line_without_a_model():
    result = asyncio.run(
        compose_photo_items(
            words=['snake'],
            source='bbc',
            level='初中',
            allow_llm=True,
            persist_reviewed=False,
        )
    )
    assert result['items']
    assert result['items'][0]['origin'] == 'safety'
    assert result['items'][0]['en'] == 'Stay back, please.'
    assert result['generated'] == []


def test_router_schema_defaults():
    payload = PhotoCoachIn(words=['cat'])
    assert payload.source == 'bbc'
    assert payload.level == '初中'
    item = PhotoCoachItemOut(word='cat', en='I see a cat.')
    assert item.emotion == '平静'
    assert item.origin == 'corpus'
