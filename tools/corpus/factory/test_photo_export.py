import unittest
from . import engine as e, teaching
from .test_engine import example, GOOD
from .photo_export import verified_row


class ExportTests(unittest.TestCase):
    def test_version_and_audit(self):
        src = dict(id='test', origin='oewn', phrase='pick up', definition='lift')
        raw = example()
        for item in raw['examples']:
            item['line'] = item['line'].replace('[pick] it [up]', '[pick up] the ball')
        card = e.validate(src, raw)
        script = teaching.author_task(card)['output']
        script.update(trigger='收玩具时',core='Pick it up.',pronunciation='连读',
                      parentTip='先示范',slot='物品',variants=['a pen','a toy'])
        for i, step in enumerate(script['phases']):
            step.update(title=str(i),say=card['examples'][i]['english'],action='指一指',
                        responses=['点头','OK.'],follow='Thank you.')
        skill = teaching.bind(card, script)
        version = e.digest(e.enc(skill))
        report = GOOD | dict(id='0001', version=version, checked=4, examples=8,
                             evidence='示范弯腰时给了孩子足够的等待时间')
        job = dict(id='0001', skill=skill, version=version, audit=report,
                   definition='lift', revised=False)
        def check():
            return verified_row('0001',src,'合格',job,report)
        self.assertEqual(check()['word'],'pick up')
        report['safe']=False
        with self.assertRaises(ValueError):
            check()
        report['safe']=True
        skill['core']='Stale'
        with self.assertRaises(ValueError):
            check()
