"""shared/exam_text.py 的清洗规则测试（离线，不依赖大模型）。"""

from __future__ import annotations

import exam_text


def test_strip_page_numbers_and_watermarks():
    raw = 'Reading Part 3\n第 1 页 共 3 页\n\n1. Question one?\n\n- 2 -\n爱快英语·内部资料  母卷'
    cleaned = exam_text.clean_text(raw)
    assert '第 1 页' not in cleaned
    assert '- 2 -' not in cleaned
    assert '内部资料' not in cleaned
    assert 'Question one?' in cleaned


def test_dehyphenate_joins_split_words():
    raw = 'The inter-\nnational school is near the park.'
    assert exam_text.dehyphenate(raw) == 'The international school is near the park.'


def test_option_prefix_normalized():
    raw = '1. Choose one.\nA、was visited\nB. were visited\nC、has visited'
    cleaned = exam_text.normalize_options(raw)
    assert 'A. was visited' in cleaned
    assert 'C. has visited' in cleaned
    assert 'A、' not in cleaned


def test_quotes_and_whitespace():
    raw = 'He said “hello”.   Too   many spaces.\n\n\n\nNext line.'
    cleaned = exam_text.normalize_punctuation(raw)
    assert '"hello"' in cleaned
    assert '   ' not in cleaned
    assert '\n\n\n' not in cleaned


def test_clean_text_idempotent():
    raw = 'Page 1\n\n第 2 页\n\n1. The inter-\nnational test.\nA、one\nB. two'
    once = exam_text.clean_text(raw)
    twice = exam_text.clean_text(once)
    assert once == twice


def test_count_questions():
    raw = '1. a\n2. b\n12、c\n第 3 题 d'
    assert exam_text.count_questions(raw) >= 3
