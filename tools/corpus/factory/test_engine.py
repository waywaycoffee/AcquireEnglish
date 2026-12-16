import tempfile
import unittest
from pathlib import Path

from tools.corpus.factory import engine as e


def example():
    return {
        "gloss": "捡起",
        "tip": "代词放中间",
        "pattern": "pick something up",
        "question": "What could you pick up?",
        "examples": [
            {
                "zh": "请把它捡起来。",
                "line": f"Please [pick] it [up] near the {noun}.",
                "scene": e.SCENES[n % 3],
                "level": e.LEVELS[n % 2],
            }
            for n, noun in enumerate(
                ["door", "gate", "desk", "shop", "pond", "road", "window", "garden"]
            )
        ],
    }


GOOD = dict.fromkeys(["meaning", "natural", "useful", "pedagogy"], 95) | {
    "safe": True,
    "issues": [],
}


class Tests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "test.db"
        self.cx = e.connect(self.path)
        self.db = self.cx.__enter__()
        self.addCleanup(self.cx.__exit__, None, None, None)
        e.initialize(self.db)
        e.seed(
            self.db, [(str(i), "pick up", "lift", "sample", 0, None) for i in range(10)]
        )
        self.jobs = [e.enqueue(self.db, str(i)) for i in range(10)]

    def test_cap(self):
        e.authorize(self.db, "once", self.jobs, 30)
        e.run(
            self.path,
            "once",
            workers=5,
            ask=lambda p, d: example() if p == e.WRITE else GOOD | {"meaning": 50},
        )
        self.assertEqual(
            self.db.execute("select count(*) from calls").fetchone()[0], 30
        )
        self.assertEqual(self.db.execute("select enabled from budget").fetchone()[0], 0)
        with self.assertRaises(e.sqlite3.IntegrityError):
            e.authorize(self.db, "once", self.jobs, 30)
        e.run(self.path, "once", ask=lambda *_: self.fail())

    def test_retry(self):
        self.assertEqual(e.enqueue(self.db, "0"), self.jobs[0])
        e.authorize(self.db, "one", self.jobs[:1], 5)
        responses = iter([{}, example(), GOOD])
        e.run(self.path, "one", ask=lambda *_: next(responses))
        r = self.db.execute("select * from job where id=?", (self.jobs[0],)).fetchone()
        self.assertEqual(r["status"], "review")
        self.assertEqual(r["attempts"], 2)
        self.assertEqual(self.db.execute("select count(*) from calls").fetchone()[0], 3)
        self.assertEqual(
            self.db.execute("select count(*) from sentence").fetchone()[0], 8
        )

    def test_validation(self):
        self.assertEqual(
            e.exercise("pick up", "Please [pick] it [up].")["answers"], ["pick", "up"]
        )
        for s in [
            "[pick up] now",
            "Please [pick up]ped a hat.",
            "Please [pick] it [off].",
            "Please [pick up] DeJáChunk now.",
        ]:
            with self.assertRaises(ValueError):
                e.exercise("pick up", s)
        card = example()
        card["examples"][1] = card["examples"][0]
        with self.assertRaises(ValueError):
            e.validate({"phrase": "pick up", "definition": "lift"}, card)

    def test_deferred(self):
        e.authorize(self.db, "outage", self.jobs[:1], 6)

        def fail(*_):
            raise TimeoutError()

        e.run(self.path, "outage", ask=fail)
        self.assertEqual(
            self.db.execute(
                "select count(*) from job where status='deferred'"
            ).fetchone()[0],
            1,
        )
        self.assertEqual(self.db.execute("select count(*) from calls").fetchone()[0], 1)
