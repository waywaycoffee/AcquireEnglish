import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from tools.question_bank import pipeline


def entry(path="KET全套资料/真题1/KET阅读.pdf", level="ket",
          stage=pipeline.DISCOVERED, sha="", note=""):
    return {"inventory_path": path, "level": level, "stage": stage,
            "sha256": sha, "note": note}


class SummaryTest(unittest.TestCase):
    def test_empty_ledger_counts_zero(self):
        summary = pipeline.summarize([])
        self.assertEqual(summary["total"], {s: 0 for s in pipeline.STAGES})
        self.assertEqual(summary["by_level"], {})

    def test_counts_per_stage_and_level(self):
        entries = [
            pipeline.normalize(entry(stage=pipeline.DISCOVERED)),
            pipeline.normalize(entry("pet/a.pdf", "pet", pipeline.PARSED)),
            pipeline.normalize(entry("fce/b.pdf", "fce", pipeline.INGESTED)),
            pipeline.normalize(entry("pet/c.pdf", "pet", pipeline.MISSING)),
        ]
        summary = pipeline.summarize(entries)
        self.assertEqual(summary["total"][pipeline.DISCOVERED], 1)
        self.assertEqual(summary["total"][pipeline.PARSED], 1)
        self.assertEqual(summary["total"][pipeline.INGESTED], 1)
        self.assertEqual(summary["total"][pipeline.MISSING], 1)
        self.assertEqual(summary["by_level"]["pet"][pipeline.PARSED], 1)
        self.assertEqual(summary["by_level"]["pet"][pipeline.MISSING], 1)

    def test_upsert_replaces_same_path(self):
        entries = pipeline.upsert([], entry(stage=pipeline.DISCOVERED))
        entries = pipeline.upsert(entries, entry(stage=pipeline.PARSED,
                                                 note="extracted"))
        self.assertEqual(len(entries), 1)
        self.assertEqual(entries[0]["stage"], pipeline.PARSED)
        self.assertEqual(entries[0]["note"], "extracted")


class ValidationTest(unittest.TestCase):
    def test_rejects_unknown_stage(self):
        problems = pipeline.validate_entry(entry(stage="archived"))
        self.assertTrue(any("stage" in p for p in problems))

    def test_rejects_unknown_level(self):
        problems = pipeline.validate_entry(entry(level="ielts"))
        self.assertTrue(any("level" in p for p in problems))

    def test_rejects_bad_sha256(self):
        problems = pipeline.validate_entry(entry(sha="xyz"))
        self.assertTrue(any("sha256" in p for p in problems))

    def test_accepts_empty_level_and_sha(self):
        problems = pipeline.validate_entry(entry(level="", sha=""))
        self.assertEqual(problems, [])

    def test_normalize_fills_defaults(self):
        normalized = pipeline.normalize(entry())
        self.assertIn("updated_at", normalized)
        self.assertEqual(normalized["sha256"], "")


class LedgerFileTest(unittest.TestCase):
    def test_save_and_load_round_trip(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "pipeline.json"
            entries = [
                pipeline.normalize(entry(stage=pipeline.DEDUPED)),
                pipeline.normalize(entry("pet/a.pdf", "pet", pipeline.ACCESSIBLE)),
            ]
            pipeline.save(path, entries)
            loaded = pipeline.load(path)
            self.assertEqual(len(loaded), 2)
            self.assertEqual(loaded[0]["inventory_path"], entries[0]["inventory_path"])

    def test_load_missing_path_is_empty(self):
        with TemporaryDirectory() as tmp:
            self.assertEqual(pipeline.load(Path(tmp) / "nope.json"), [])

    def test_load_rejects_duplicate_path(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "pipeline.json"
            path.write_text(json.dumps([entry(), entry()]), encoding="utf-8")
            with self.assertRaises(pipeline.PipelineError):
                pipeline.load(path)


if __name__ == "__main__":
    unittest.main()
