import unittest
from .test_engine import example, GOOD
from . import teaching as t, workbuddy as w
from unittest.mock import patch


class TeachingTests(unittest.TestCase):
    def test_script_and_stale_source(self):
        card=example() | dict(senseId='demo',phrase='pick up')
        task=t.author_task(card)
        script=task['output']
        with self.assertRaises(ValueError):
            t.bind(card,script)
        script.update(trigger='收玩具时',core='Pick it up.',pronunciation='连读',
                      parentTip='先示范',slot='物品',variants=['a pen','a toy'])
        for i,step in enumerate(script['phases']):
            step.update(title=str(i),say=card['examples'][i]['line'],action='指一指',
                        responses=['点头','OK.'],follow='Thank you.')
        skill=t.bind(card,script)
        self.assertEqual([x['id'] for x in skill['examples']],
                         [k for p in skill['phases'] for k in p['exampleIds']])
        with self.assertRaises(ValueError):
            t.bind(card|dict(tip='已修改'),script)

    def test_feedback(self):
        report=GOOD|dict(id='001',phrase='pick up',checked=8,
                         issues=[dict(sentence=3,reason='搭配不当')])
        with patch.object(w,'validate',return_value=example()):
            args=('001',dict(phrase='pick up',definition='lift'),dict(id='001'),
                  dict(card=example(),reply=dict(job='job')))
            self.assertEqual(w.request(*args,report)['check']['issues'],['第3句：搭配不当'])
            with self.assertRaises(ValueError):
                w.request(*args,report|dict(checked=7))
