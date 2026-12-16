from . import scene_loop as loop
from . import test_doubao
from .test_engine import GOOD
import unittest
from unittest.mock import patch
from . import doubao as d


class SceneLoopTests(unittest.TestCase):
    setUp=test_doubao.HandoffTests.setUp
    submit=test_doubao.HandoffTests.submit

    def test_rewrite_and_version(self):
        self.submit()
        with patch.object(d,'BASE',d.ROOT.parent):
            self.exercise()

    def exercise(self):
        name='001.json'
        for folder in ['场景编写任务','场景交稿','场景审核任务','场景审核回执','场景退修','场景合格','场景待审','例句修订']:
            (d.BASE/folder).mkdir()
        source=loop.read(d.PRIVATE/'manifest.json')['001']
        def step():
            return loop.process('001',source)
        self.assertEqual(step(),'待生产')
        script=loop.read(d.BASE/'场景编写任务'/name)['output']
        script.update(trigger='收玩具时',core='Pick it up.',pronunciation='连读',
                      parentTip='先示范',slot='物品',variants=['a pen','a toy'])
        for n,phase in enumerate(script['phases']):
            phase.update(title=str(n),say=str(n),action='弯腰',responses=['点头','OK'],follow='Thanks.')
        path=d.BASE/'场景交稿'/name
        d.write(path,script)
        self.assertEqual(step(),'待审核')
        def report(**kw):
            job=loop.read(d.BASE/'场景审核任务'/name)
            d.write(d.BASE/'场景审核回执'/name,GOOD|dict(id='001',version=job['version'],
                    checked=4,examples=8,evidence='示范弯腰时给了孩子足够的等待时间')|kw)
        report(issues=['动作重复'])
        self.assertEqual(step(),'待返工')
        script['phases'][1]['action']='指向桌面'
        d.write(path,script)
        self.assertEqual(step(),'待审核')
        self.assertFalse((d.BASE/'场景退修'/name).exists())
        report()
        self.assertEqual(step(),'待原卡复核')
        report(originalVerified=True)
        self.assertEqual(step(),'合格')
        reply=d.BASE/'场景审核回执'/name
        d.write(reply,loop.read(reply)|dict(safe=False,issues=['危险动作']))
        self.assertEqual(step(),'安全隔离')
        reply.unlink()
        self.assertEqual(step(),'待审核')
        report()
        (d.PRIVATE/'独立审核').mkdir()
        receipt=loop.read(d.PRIVATE/'已收'/name)
        d.write(d.PRIVATE/'独立审核'/name,dict(status='review',check=GOOD,
                digest=loop.e.digest(loop.e.enc(receipt['card']))))
        self.assertEqual(step(),'合格')
        script['sourceHash']='old'
        d.write(path,script)
        self.assertEqual(step(),'待返工')
        self.assertFalse((d.BASE/'场景合格'/name).exists())
