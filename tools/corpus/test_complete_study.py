import json
import os
import sqlite3
import unittest
from pathlib import Path

from tools.corpus.complete_study import exercise


class PracticeTests(unittest.TestCase):
    def test_parts(self):
        self.assertEqual(
            exercise("Pick it up.", [{"start": 0, "end": 4}, {"start": 8, "end": 10}]),
            ("____ it ____.", ["Pick", "up"]),
        )
        with self.assertRaises(ValueError):
            exercise("Go.", [])

    @unittest.skipUnless(os.getenv("AE_PRIVATE_DIR"), "requires private export")
    def test_roundtrip(self):
        path = Path(os.environ["AE_PRIVATE_DIR"]) / "study-reference.sqlite"
        db = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
        examples = set(
            db.execute(
                "select card_id,english,chinese from examples where method not in ('recall','indirect')"
            )
        )
        remaining = {key for (key,) in db.execute("select id from cards")}
        for key, prompt, encoded, zh in db.execute(
            "select card_id,prompt,answers,hint from practice"
        ):
            answers = json.loads(encoded)
            self.assertTrue(answers and all(a.strip() for a in answers))
            self.assertEqual(prompt.count("____"), len(answers))
            for a in answers:
                prompt = prompt.replace("____", a, 1)
            self.assertTrue((key, prompt, zh) in examples)
            remaining.remove(key)
        self.assertFalse(remaining)
        db.close()
