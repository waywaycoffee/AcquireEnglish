import json
import tempfile
import unittest
from pathlib import Path

from scripts.dev.route_report import assessment, build


class RouteReportTests(unittest.TestCase):
    def test_budget_and_refresh_rate(self):
        row = dict(status='opened', frames=100, p95Us=12000, budgetUs=16667, slow=1)
        self.assertEqual(assessment(row), 'within')
        for change in (dict(slow=2), dict(budgetUs=8333)):
            self.assertEqual(assessment({**row, **change}), 'over')
        self.assertEqual(assessment(dict(row, frames=29)), 'short')
        self.assertEqual(assessment(dict(row, frames=0)), 'miss')
        self.assertEqual(assessment(dict(row, status='redirect')), 'miss')

    def test_report_keeps_skipped_paths_and_short_samples(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'run.jsonl'
            path.write_text('\n'.join(map(json.dumps, [
                dict(inventory=['/a', '/b', 'push/example']),
                dict(path='/a', status='redirect'),
                dict(path='push/example', status='opened', frames=12, slow=0,
                     p95Us=2000, budgetUs=16667, interval95Us=16667,
                     activeFps=60, longGaps=0, passes=3),
                dict(finished=True),
            ])))
            build(path)
            result = path.with_suffix('.html').read_text()
            self.assertIn('短样本 1', result)
            self.assertIn('无有效样本 2', result)
            self.assertIn('预算内 0', result)
            self.assertIn('/b', result)
