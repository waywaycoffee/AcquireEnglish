import json
import os
import sqlite3
import unittest
from pathlib import Path

from tools.corpus.study_reference import banned, normalized, rewrite


class StudyTest(unittest.TestCase):
    def test_brand(self):
        for v in ["DÉJÀ", "deJaChunk", "ＤＥＪＡ-Vocab", "Ｄ e. j_a"]:
            self.assertTrue(banned(v))
        self.assertFalse(banned("pick up"))

    def test_question(self):
        tokens = [
            [0, "She", "PRP", "nsubj", 1, "she"],
            [4, "picked", "VBD", "ROOT", 1, "pick"],
            [11, "up", "RP", "prt", 1, "up"],
            [14, "rocks", "NNS", "dobj", 1, "rock"],
            [19, ".", ".", "punct", 1, "."],
        ]
        ranges = [{"start": 4, "end": 13}]
        self.assertEqual(
            rewrite("She picked up rocks.", "她捡了石头。", tokens, ranges),
            ("Did she pick up rocks?", "她捡了石头吗？", "recall"),
        )
        self.assertIsNone(rewrite("She picked up rocks.", "DejaVocab", tokens, ranges))

    @unittest.skipUnless(os.getenv("AE_PRIVATE_DIR"), "local study export required")
    def test_export(self):
        def read(name):
            return sqlite3.connect(
                (Path(os.environ["AE_PRIVATE_DIR"]) / name).as_uri() + "?mode=ro",
                uri=True,
            )

        source = read("phrases-v1.sqlite")
        study = read("study-reference.sqlite")
        self.assertEqual(study.execute("pragma integrity_check").fetchone()[0], "ok")
        old = {
            normalized(row[0]) for row in source.execute("select english from examples")
        }
        for (table,) in study.execute(
            "select name from sqlite_master where type='table'"
        ):
            for row in study.execute(
                'select * from "' + table.replace('"', '""') + '"'
            ):
                self.assertFalse(
                    any(banned(x) for x in row if isinstance(x, str)), table
                )
        for en, spans in study.execute("select english,cloze_ranges from examples"):
            key = normalized(en)
            self.assertFalse(key in old)
            old.add(key)
            end = 0
            for span in json.loads(spans):
                self.assertTrue(end <= span["start"] < span["end"] <= len(en))
                end = span["end"]
