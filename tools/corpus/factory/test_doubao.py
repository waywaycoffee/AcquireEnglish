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

    def test_large_batch_isolated(self):
        with patch.multiple(d,ROOT=d.ROOT/"large",PRIVATE=d.PRIVATE/"large"):
            d.prepare([dict(id=str(i),phrase="look for",definition="seek") for i in range(1000)])
            self.assertEqual(len(list((d.ROOT/"任务").glob("*.json"))),100)
            self.assertIn('"0001"',(d.ROOT/"任务/001.json").read_text())
            self.assertIn('"1000"',(d.ROOT/"任务/100.json").read_text())

    def test_independent_audit(self):
        import json
        from unittest.mock import Mock
        from . import independent as audit
        from .audit_receipt import save
        from .test_engine import GOOD
        self.submit()
        model=Mock(host="100.64.0.10",model="qwen3:30b")
        model.ask.return_value=GOOD
        model.vram.return_value=1234
        receipt=json.loads((d.PRIVATE/"已收/001.json").read_text())
        req=audit.assess(model,json.loads((d.PRIVATE/"manifest.json").read_text())["001"],receipt)
        with self.assertRaises(ValueError):
            save(self.db,req|dict(digest="stale"))
        with self.assertRaises(ValueError):
            save(self.db,req|dict(check=GOOD|dict(meaning=50)))
        self.assertEqual(save(self.db,req),"review")
        self.assertEqual(save(self.db,req),"review")
        self.assertEqual(self.db.execute("select count(*) from sentence").fetchone()[0],8)
        self.assertEqual(self.db.execute("select count(*) from calls").fetchone()[0],0)
        with self.assertRaises(ValueError):
            save(self.db,req|dict(check=GOOD|dict(safe=False,issues=["不安全"])))

    def test_audit_routing(self):
        from .independent import resolve,connect
        gpu=dict(DNSName="7900-xtx.example.",Online=True,TailscaleIPs=["100.64.1.2"])
        self.assertIsNone(resolve([gpu|dict(Online=False)]))
        self.assertIsNone(resolve([gpu,gpu]))
        self.assertEqual(resolve([gpu]),"100.64.1.2")
        self.assertIsNone(resolve([gpu|dict(DNSName="5060ti.example.")]))
        with self.assertRaises(ValueError):
            connect("100.115.252.55","qwen3:30b",11434)

    def test_frequency_counts_each_sentence_once(self):
        from .frequency import count
        token=lambda w,base: [0,w,"","",0,base]
        row=[token("Goes","go"),token("to","to")]*2
        n,f=count([("first",row),("duplicate",row)],{"go to","goes to"})
        self.assertEqual(n,1)
        self.assertEqual(f,{"go to":1,"goes to":1})
