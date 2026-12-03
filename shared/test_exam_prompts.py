"""shared/exam_prompts.py 测试：prompt 渲染 + 题目规整。"""

from __future__ import annotations

import exam_prompts


def test_pack_has_core_prompts():
    names = exam_prompts.prompt_names()
    for expected in (
        'decompose_english_paper',
        'decompose_with_answers',
        'rewrite_for_copyright',
        'tag_question',
        'generate_similar',
        'answer_cross_check',
        'deeptutor_full_paper',
    ):
        assert expected in names


def test_compose_prompt_replaces_variables():
    prompt = exam_prompts.compose_prompt('decompose_english_paper', text='1. Hello.')
    assert '1. Hello.' in prompt['user']
    assert '{{text}}' not in prompt['user']
    assert prompt['system']


def test_compose_prompt_keeps_unknown_placeholder():
    prompt = exam_prompts.compose_prompt('tag_question', question_json={'stem': 'x'})
    assert '"stem": "x"' in prompt['user']
    assert '{{point_list}}' in prompt['user']


def test_compose_prompt_unknown_name_raises():
    try:
        exam_prompts.compose_prompt('nope')
    except KeyError:
        return
    raise AssertionError('expected KeyError')


def test_extract_json_tolerates_fence_and_prose():
    raw = 'Here you go:\n```json\n[{"stem":"Q1","options":[{"key":"A","text":"a"}],"answer":"A"}]\n```'
    parsed = exam_prompts.extract_json(raw)
    assert isinstance(parsed, list)
    assert parsed[0]['stem'] == 'Q1'


def test_extract_json_returns_none_for_garbage():
    assert exam_prompts.extract_json('not json at all') is None


def test_normalize_question_shape():
    question, issues = exam_prompts.normalize_question({
        'q_no': 1,
        'q_type': 'single',
        'stem': 'Choose the correct option.',
        'options': ['A、one', 'B. two', 'C、three'],
        'answer': 'B',
        'point_id': 'grammar.tense',
        'cefr_level': 'a2',
        'difficulty': 9,
        'word_ids': ['Museum', ' '],
    })
    assert issues == []
    assert question['q_type'] == 'single'
    assert [o['key'] for o in question['options']] == ['A', 'B', 'C']
    assert question['cefr_level'] == 'A2'
    assert question['difficulty'] == 3
    assert question['word_ids'] == ['museum']
    assert question['needs_review'] is False


def test_normalize_question_flags_answer_outside_options():
    question, issues = exam_prompts.normalize_question({
        'q_type': 'single',
        'stem': 'Pick one.',
        'options': [{'key': 'A', 'text': 'a'}, {'key': 'B', 'text': 'b'}],
        'answer': 'D',
    })
    assert 'answer_not_in_options' in issues
    assert question['needs_review'] is True


def test_normalize_question_empty_answer_needs_review():
    question, _ = exam_prompts.normalize_question({
        'q_type': 'reading',
        'stem': 'Why?',
        'options': [{'key': 'A', 'text': 'a'}],
        'answer': '',
    })
    assert question['needs_review'] is True


def test_normalize_question_drops_empty_stem():
    question, issues = exam_prompts.normalize_question({'stem': '  '})
    assert question is None
    assert 'empty_stem' in issues


def test_normalize_questions_dedupes_and_counts_issues():
    items = [
        {'q_no': 1, 'q_type': 'single', 'stem': 'Same', 'options': [{'key': 'A', 'text': 'a'}], 'answer': 'A'},
        {'q_no': 1, 'q_type': 'single', 'stem': 'Same', 'options': [{'key': 'A', 'text': 'a'}], 'answer': 'A'},
        {'q_no': 2, 'q_type': 'single', 'stem': '', 'options': []},
    ]
    questions, issues = exam_prompts.normalize_questions(items)
    assert len(questions) == 1
    assert any('duplicate' in issue for issue in issues)
    assert any('empty_stem' in issue for issue in issues)


def test_normalize_questions_accepts_wrapped_dict():
    questions, issues = exam_prompts.normalize_questions({'questions': [
        {'q_no': 7, 'q_type': 'cloze', 'stem': 'Fill in.', 'options': [{'key': 'A', 'text': 'a'}], 'answer': 'A'}
    ]})
    assert len(questions) == 1
    assert not issues
