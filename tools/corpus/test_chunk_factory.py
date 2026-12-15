import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.corpus import chunk_factory as f


class ChunkProduction(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.work = self.root / "work"
        self.queue = [
            {"phrase": "heavy rain", "evidence": "Heavy rain is expected tomorrow."}
        ]
        self.card = {
            "id": "rain.heavy",
            "status": "approved",
            "reviewer": "editor",
            "phrase": "heavy rain",
            "scene": "出行",
            "gloss": "大雨",
            "setup": "The sky is dark.",
            "line": "The [heavy rain] has stopped.",
            "question": "Will it rain again?",
        }

    def test_sense_cues(self):
        row = dict(self.card, cues=["storm", "sky", "storm"])
        word = f.compile_book(self.queue, [row])["words"][0]
        self.assertEqual(word["cues"], ["storm", "sky"])
        for bad in ("text", ["wrong cue"], [None], ["x"] * 33):
            with self.assertRaises(ValueError):
                f.compile_book(self.queue, [dict(row, cues=bad)])

    def test_split_and_boundary(self):
        matches = dict(f.grams("She picked it up. Wait here!"))
        self.assertEqual(matches["pick up"], [(4, 10), (14, 16)])
        self.assertNotIn("up wait", matches)

    def test_input_policy_dedup_and_removal(self):
        root = self.root
        (root / "registry").write_text(
            f.dump({"source_key": "owned", "risk_level": "low"})
        )
        manifest = root / "sources.json"
        manifest.write_text(
            f.dump(
                [
                    {
                        "format": "corpus",
                        "file": "lines",
                        "allow": ["owned"],
                        "use": "review",
                        "registry": "registry",
                    }
                ]
            )
        )
        first = {
            "source_key": "owned",
            "source_ref": "a",
            "quality_status": "reviewed",
            "sentence_en": "Heavy rain falls.",
        }
        rows = [
            first,
            first,
            {**first, "source_key": "private"},
            {**first, "quality_status": "draft"},
        ]
        (root / "lines").write_text("\n".join(map(f.dump, rows)))
        queue, stats = f.scan(self.work, manifest, root, 1)
        self.assertEqual(stats["excluded"], 2)
        self.assertEqual(stats["duplicates"], 1)
        self.assertIn("heavy rain", [r["phrase"] for r in queue])
        self.assertEqual(f.scan(self.work, manifest, root, 1)[0], queue)
        (root / "lines").write_text("")
        self.assertEqual(f.scan(self.work, manifest, root, 1)[0], [])
        db = sqlite3.connect(self.work / "evidence.sqlite3")
        self.addCleanup(db.close)
        self.assertEqual(db.execute("select count(*) from evidence").fetchone()[0], 0)

    def test_invalid_and_unapproved(self):
        for bad in [
            {"status": "draft"},
            {"status": "rejected"},
            {"reviewer": ""},
            {"line": "No cloze"},
            {"line": "[Heavy rain] is expected tomorrow."},
            {"phrase": "not present"},
            {"id": ""},
        ]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                f.compile_book(self.queue, [{**self.card, **bad}])
        with self.assertRaises(ValueError):
            f.compile_book(self.queue, [self.card, self.card])

    def test_publish_guard_and_history(self):
        target = self.root / "books"
        book = f.compile_book(self.queue, [self.card, {**self.card, "status": "draft"}])
        self.assertEqual(len(book["words"]), 1)
        self.assertNotIn("evidence", f.dump(book))
        self.assertEqual(f.publish(self.work, book, target), "published")
        self.assertEqual(f.publish(self.work, book, target), "unchanged")
        with self.assertRaises(ValueError):
            f.publish(self.work, {**book, "words": []}, target)
        self.assertEqual(json.loads((target / (f.BOOK + ".json")).read_text()), book)
        newer = f.compile_book(
            self.queue, [{**self.card, "setup": "My shoes are wet."}]
        )
        f.publish(self.work, newer, target)
        self.assertEqual(len(list((self.work / "history").glob("*.json"))), 1)

    def test_ai_output_cannot_approve_itself(self):
        import httpx
        from app.services import llm_env

        with (
            patch.object(
                llm_env,
                "resolve_deepseek",
                return_value={
                    "model": "test",
                    "key": "fake",
                    "base": "https://example.invalid",
                },
            ),
            patch.object(httpx, "post") as post,
        ):
            post.return_value.json.return_value = {
                "choices": [{"message": {"content": f.dump(self.card)}}]
            }
            self.assertEqual(f.suggest(self.queue, [], self.work, 1), 1)
            self.assertEqual(f.suggest(self.queue, [], self.work, 1), 0)
            self.assertEqual(post.call_count, 1)
            self.assertNotIn(self.queue[0]["evidence"], str(post.call_args))
            draft = json.loads(next((self.work / "drafts").glob("*.json")).read_text())
            self.assertEqual(draft["status"], "draft")
            self.assertNotIn("reviewer", draft)
