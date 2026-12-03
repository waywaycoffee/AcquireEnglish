"""题型库种子数据测试：抽题、去重、共享题干、覆盖统计。"""

from __future__ import annotations

import exam_seed


def test_coverage_counts_points():
    counts = exam_seed.coverage()
    assert counts
    assert sum(counts.values()) == len(exam_seed.load_questions())


def test_pick_by_point_returns_items_within_count():
    result = exam_seed.pick_questions(point_id='reading.detail', count=3)
    assert result['items']
    assert result['returned'] <= 3
    assert all(item['point_id'] == 'reading.detail' for item in result['items'])


def test_pick_empty_pool_reports_gap():
    result = exam_seed.pick_questions(point_id='point.does.not.exist', count=5)
    assert result['items'] == []
    assert result['gap'] == 5


def test_pick_excludes_given_ids():
    result = exam_seed.pick_questions(point_id='reading.detail', exclude_q_ids=[3, 4], count=5)
    assert all(item['q_no'] not in {3, 4} for item in result['items'])


def test_shared_passage_is_attached():
    result = exam_seed.pick_questions(point_id='reading.detail', count=5)
    reading = [item for item in result['items'] if item.get('stem_group')]
    assert reading
    assert all(item['passage'] for item in reading)


def test_group_by_passage_merges_answers():
    result = exam_seed.pick_questions(point_id='reading.detail', count=5)
    groups = exam_seed.group_by_passage(result['items'])
    assert any(len(group['questions']) >= 1 for group in groups)
    passage_groups = [g for g in groups if g['passage']]
    assert passage_groups


def test_exam_filter():
    result = exam_seed.pick_questions(exam='KET', count=5)
    assert result['items']
    assert all('KET' in item['exam_tags'] for item in result['items'])


def test_difficulty_mix_prefers_simple_first():
    result = exam_seed.pick_questions(count=3, seed=7)
    difficulties = [item['difficulty'] for item in result['items']]
    assert difficulties[0] == 1


def test_point_gaps_threshold():
    gaps = exam_seed.point_gaps(5)
    # 种子只有 6 题，所有考点都不足 5 题，正好验证缺口报表
    assert gaps
    assert gaps['reading.detail'] == 2
    assert exam_seed.point_gaps(1) == {}
