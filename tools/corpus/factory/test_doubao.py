import os
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path
from . import doubao as d, engine as e, doubao_import as ingest
from .test_engine import example


class HandoffTests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base=Path(tmp.name)
        p=patch.multiple(d,ROOT=base/"exchange",PRIVATE=base/"control")
        p.start()
        self.addCleanup(p.stop)
        cx=e.connect(":memory:")
        self.db=cx.__enter__()
        self.addCleanup(cx.__exit__,None,None,None)
        e.initialize(self.db)
        e.seed(self.db,[(i,"pick up","lift","test",0,None) for i in "ab"])
        d.prepare([dict(r) for r in self.db.execute("select * from seed")])
        self.lesson=example()|dict(id="001",phrase="pick up")
        for row in self.lesson["examples"]:
            row["line"]=row["line"].replace("[pick] it [up]", "[pick up] a pen")
        self.item=dict(sense="a",fingerprint=e.digest("lift"),lesson=self.lesson)

    def submit(self):
        path=d.ROOT/"交稿"/"001.json"
        d.write(path,self.lesson)
        os.utime(path,(1,1))
        return d.collect(lambda items:[ingest.ingest(self.db,i) for i in items])

    def test_return_repair_replay(self):
        self.lesson["question"]="What"
        self.assertEqual(self.submit()["rework"],1)
        self.lesson["question"]="What can you pick up?"
        self.assertEqual(self.submit()["received"],1)
        self.assertFalse((d.ROOT/"返工/001.json").exists())
        self.assertTrue(ingest.ingest(self.db,self.item)["duplicate"])
        self.assertEqual(self.db.execute("select status from job").fetchone()[0],"audit")
        self.assertEqual(self.db.execute("select count(*) from event").fetchone()[0],1)
        self.assertEqual(self.db.execute("select count(*) from calls").fetchone()[0],0)

    def test_reject_overwrite_and_duplicate(self):
        ingest.ingest(self.db,self.item)
        with self.assertRaises(ValueError):
            ingest.ingest(self.db,self.item|dict(sense="b"))
        self.lesson["gloss"]="拿起"
        with self.assertRaises(ValueError):
            ingest.ingest(self.db,self.item)
        self.assertEqual(self.db.execute("select count(*) from job").fetchone()[0],1)

    def test_invalid_binding(self):
        self.lesson["id"]="002"
        self.assertEqual(self.submit()["rework"],1)
        with self.assertRaises(ValueError):
            ingest.ingest(self.db,self.item|dict(fingerprint="bad"))
        self.assertFalse(self.db.execute("select 1 from job").fetchone())

    def test_read_only_progress(self):
        from .doubao_view import render
        stats=self.submit()
        render(d.ROOT,d.PRIVATE,stats)
        html=(d.ROOT/"豆包试产进度.html").read_text()
        self.assertEqual(html.count("<details>"),8)
        self.assertIn("已收 1 / 2",html)
        self.assertIn("Please ____ a pen",html)
        self.assertNotIn("fingerprint",html)

    def test_interrupted_receipt(self):
        path=d.ROOT/"交稿/001.json"
        d.write(path,self.lesson)
        os.utime(path,(1,1))
        def lost(items):
            ingest.ingest(self.db,items[0])
            raise ConnectionError()
        with self.assertRaises(ConnectionError):
            d.collect(lost)
        self.assertEqual(self.submit()["received"],1)
        self.assertEqual(self.db.execute("select count(*) from event").fetchone()[0],1)

    def test_revision_requires_exact_pending_version(self):
        from .doubao_revise import revise
        self.submit()
        self.lesson["tip"]="请把代词放在两个词中间"
        d.write(d.ROOT/"交稿/001.json",self.lesson)
        def send(items):
            return [ingest.ingest(self.db,i) for i in items]
        revise("001",send)
        self.assertEqual(self.db.execute("select count(*) from event").fetchone()[0],2)
        self.assertEqual(len(list((d.PRIVATE/"历史").glob("*.json"))),1)
        self.lesson["tip"]="另一个版本"
        with self.assertRaises(ValueError):
            ingest.ingest(self.db,self.item|dict(replace="stale"))
        self.db.execute("update job set status='review'")
        self.lesson["tip"]="用法提示"
        d.write(d.ROOT/"交稿/001.json",self.lesson)
        with self.assertRaises(ValueError):
            revise("001",send)
