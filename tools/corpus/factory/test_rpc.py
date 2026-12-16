import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from . import engine as e
from . import rpc, worker
from .test_engine import GOOD, example


class RpcTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "store.sqlite3"
        cx = e.connect(self.path)
        self.db = cx.__enter__()
        self.addCleanup(cx.__exit__, None, None, None)
        e.initialize(self.db)
        e.seed(
            self.db,
            [
                ("a", "pick up", "take by hand", "sample", 1, "syn"),
                ("b", "pick up", "collect a passenger", "sample", 1, "syn2"),
            ],
        )

    def call(self, op, **args):
        return rpc.dispatch(self.db, dict(op=op, **args))

    def test_workflow(self):
        with self.assertRaises(ValueError):
            self.call("generate", senses=["a", "missing"])
        self.assertFalse(self.call("list"))
        tasks = self.call("generate", senses=["a", "b", "a"])
        self.assertEqual(len(tasks), 2)
        j = tasks[0]["id"]
        req = {"batch": "one", "jobs": [j], "max_calls": 3}
        with self.assertRaises(ValueError):
            self.call("decide", decision="approved", id=j, note="foo")
        worker.start(
            self.path, req, ask=lambda p, d: example() if p == e.WRITE else GOOD
        )
        with self.assertRaises(ValueError):
            self.call("export", ids=[j])
        self.call("decide", decision="approved", id=j, note="通过")
        self.assertEqual(len(self.call("export", ids=[j])["cards"]), 1)
        self.assertEqual(self.call("stats")["enabled"], 0)

    def test_analyze(self):
        found = self.call(
            "analyze", english="Please pick up the ball.", zh="请把球捡起来。"
        )
        self.assertEqual(len(found[0]["senses"]), 2)
        self.assertEqual(found[0]["exercises"][0]["prompt"], "Please ____ the ball.")
        self.assertEqual(self.call("stats")["requests"], 0)

    def test_edit(self):
        j = self.call("generate", senses=["a"])[0]["id"]
        worker.start(
            self.path,
            {"batch": "once", "jobs": [j], "max_calls": 1},
            ask=lambda *_: {"skip": True},
        )
        self.call("repair", id=j, lesson=example() | {"pattern": "pick up + 物品"})
        self.assertEqual(self.call("get", id=j)["status"], "audit")
        with self.assertRaises(ValueError):
            self.call("decide", id=j, decision="approved", note="ok")
        worker.start(
            self.path,
            {"batch": "again", "jobs": [j], "max_calls": 1},
            ask=lambda *_: GOOD,
        )
        self.assertEqual(self.call("get", id=j)["status"], "review")

    def test_resume_after_interruption(self):
        j = self.call("generate", senses=["a"])[0]["id"]
        e.authorize(self.db, "stopped", [j], 4)

        def power_loss(*_):
            raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt):
            e.step(self.db, "stopped", j, power_loss)
        self.assertEqual(self.call("get", id=j)["status"], "running")
        worker.start(
            self.path,
            {"batch": "resumed", "jobs": [j], "max_calls": 2},
            ask=lambda prompt, data: example() if prompt == e.WRITE else GOOD,
        )
        self.assertEqual(self.call("get", id=j)["status"], "review")
        self.assertEqual(self.call("stats")["enabled"], 0)
        self.assertEqual(self.call("stats")["requests"], 3)

    def test_cross_card_duplicate(self):
        tasks = self.call("generate", senses=["a", "b"])
        result = worker.start(
            self.path,
            {"batch": "dupe", "jobs": [t["id"] for t in tasks], "max_calls": 4},
            ask=lambda prompt, data: example() if prompt == e.WRITE else GOOD,
        )
        self.assertEqual(result["status"], {"review": 1, "exception": 1})
        self.assertEqual(self.call("stats")["machine_checked_examples"], 8)

    def test_prevent_unapproved_worker(self):
        with self.assertRaises(ValueError):
            self.call("produce", batch="bad", jobs=[], max_calls=9)
        self.assertEqual(self.call("stats")["requests"], 0)
