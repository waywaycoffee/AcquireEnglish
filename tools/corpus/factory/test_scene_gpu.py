import unittest
from unittest.mock import Mock

from . import scene_gpu as gpu
from .test_engine import GOOD, example


class OfflineWorkerTests(unittest.TestCase):
    def test_review_requires_revision_and_binds_digest(self):
        model=Mock(model='reviewer')
        job=dict(id='0042',version='abc',revised=True)
        reply=dict(GOOD,checked=4,examples=8,originalVerified=True,
                   evidence='家长蹲下去捡积木的动作配合台词很贴切')
        model.ask.return_value=reply
        with self.assertRaises(ValueError):
            gpu.audit(model,job)
        reply.update(revisionVerified=True,version='wrong')
        self.assertEqual(gpu.audit(model,job)['version'],'abc')

    def test_writer_cannot_choose_example_ids(self):
        model=Mock(model='writer')
        card=example()|dict(senseId='demo',phrase='pick up')
        model.ask.return_value=dict(trigger='收积木',core='Pick it up.',
            pronunciation='连读',parentTip='先示范',slot='物品',variants=['a pen','a toy'],
            phases=[dict(title=str(i),action='蹲下',say=str(i),responses=['点头','OK'],
                         follow='Thanks.',exampleIds=['fake']) for i in range(4)])
        out=gpu.write_scene(model,dict(definition='lift'),card,[])
        self.assertEqual(len({k for step in out['phases'] for k in step['exampleIds']}),8)

    def test_fresh_work_is_not_starved_by_repair(self):
        status={'0001':'待返工','0002':'原卡待修','0003':'原卡待修','0044':'待生产'}
        selected=gpu.next_keys(status,status,gpu.WRITES,{},3)
        self.assertEqual(selected,['0001','0002','0044'])
