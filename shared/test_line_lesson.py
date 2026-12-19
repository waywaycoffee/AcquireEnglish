"""Line-lesson matcher: highlight cues, glosses, and rewritten quizzes."""

from __future__ import annotations

import line_lesson


def test_would_you_mind_highlights_and_sets_quiz():
    hit = line_lesson.match_sentence('Would you mind opening the window?')
    assert hit['patterns'][0]['id'] == 'would-you-mind'
    assert hit['patterns'][0]['ranges']
    assert any(row['word'] == 'window' for row in hit['glosses'])
    assert line_lesson.answers_match(
        'would you mind closing the door',
        hit['quiz']['answer'],
    )


def test_the_more_needs_two_cues():
    once = line_lesson.match_sentence('I want the more useful plan.')
    assert all(row['id'] != 'the-more' for row in once['patterns'])
    twice = line_lesson.match_sentence('The more you read, the more you learn.')
    assert twice['patterns'][0]['id'] == 'the-more'
    assert len(twice['patterns'][0]['ranges']) == 2


def test_page_keeps_only_matching_sentences():
    page = line_lesson.match_text(
        'The cat sat down. Call me as soon as you arrive. Then we ate.',
    )
    assert [row['sentence'] for row in page['sentences']] == [
        'Call me as soon as you arrive.',
    ]


def test_catalog_has_expression_course():
    assert len(line_lesson.expressions()) >= 8
    assert len(line_lesson.patterns()) >= 8
