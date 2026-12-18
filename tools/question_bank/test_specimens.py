"""Tests for the 47 Part-type specimen acceptance and the batch gate."""

import json
import tempfile
import unittest
from pathlib import Path

from tools.question_bank import batch, specimens, spec


def fake_report(passed=47, failed=0, blocked=0, total=47):
    items = []
    for i in range(passed):
        items.append({"id": f"x-{i}", "status": specimens.PASSED})
    for i in range(failed):
        items.append({"id": f"f-{i}", "status": specimens.FAILED})
    for i in range(blocked):
        items.append({"id": f"b-{i}", "status": specimens.BLOCKED})
    return {"total": total, "passed": passed, "failed": failed,
            "blocked": blocked, "specimens": items}


class FixtureTests(unittest.TestCase):
    def test_fixture_covers_all_47_part_types(self):
        data = specimens.load_fixture()
        ids = [p["id"] for p in data["parts"]]
        self.assertEqual(len(ids), spec.TOTAL_PARTS)
        self.assertEqual(len(set(ids)), spec.TOTAL_PARTS)
        counts = {"ket": 0, "pet": 0, "fce": 0}
        for entry in data["parts"]:
            counts[entry["level"]] += 1
            self.assertTrue(entry["pages"])
            self.assertEqual(len(entry["pdf_sha256"]), 64)
            if entry["skill"] in (spec.READING, spec.GRAMMAR,
                                  spec.LISTENING):
                self.assertTrue(entry["question_numbers"])
                self.assertIsNotNone(entry["answers"])
            if entry["skill"] == spec.WRITING:
                self.assertIsNotNone(entry["word_limit"])
            if entry["skill"] == spec.SPEAKING:
                self.assertTrue(entry["speaking_minutes"])
        self.assertEqual(counts, {"ket": 14, "pet": 16, "fce": 17})

    def test_fixture_fails_loudly_when_a_part_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "bad.json"
            data = specimens.load_fixture()
            data["parts"] = data["parts"][:-1]
            path.write_text(json.dumps(data), encoding="utf-8")
            with self.assertRaises(ValueError):
                specimens.load_fixture(path)


class AcceptanceTests(unittest.TestCase):
    def test_missing_sources_are_blocked_not_passed(self):
        data = specimens.load_fixture()
        with tempfile.TemporaryDirectory() as tmp:
            result = specimens.accept_specimen(data["parts"][0], tmp)
        self.assertEqual(result.status, specimens.BLOCKED)
        self.assertFalse(result.passed)
        self.assertEqual(result.checks[0].status, specimens.BLOCKED)

    def test_empty_samples_dir_blocks_every_specimen(self):
        with tempfile.TemporaryDirectory() as tmp:
            report = specimens.accept_all(tmp)
        self.assertEqual(report["total"], 47)
        self.assertEqual(report["passed"], 0)
        self.assertEqual(report["blocked"], 47)
        self.assertFalse(report["all_passed"])

    def test_write_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "acc"
            json_path, md_path = specimens.write_report(
                specimens.accept_all(Path(tmp) / "none"), out)
            payload = json.loads(json_path.read_text(encoding="utf-8"))
            self.assertEqual(payload["total"], 47)
            text = md_path.read_text(encoding="utf-8")
            self.assertIn("通过：0/47", text)
            self.assertIn("阻塞项", text)


class BatchGateTests(unittest.TestCase):
    def test_gate_requires_exact_47_of_47(self):
        with self.assertRaises(batch.BatchBlocked):
            batch.require_gate(fake_report(passed=46, blocked=1))
        with self.assertRaises(batch.BatchBlocked):
            batch.require_gate(fake_report(passed=46, failed=1))
        with self.assertRaises(batch.BatchBlocked):
            batch.require_gate(fake_report(passed=46, total=46))
        self.assertIsNone(batch.require_gate(fake_report()))

    def test_run_batch_refuses_when_blocked(self):
        with self.assertRaises(batch.BatchBlocked):
            batch.run_batch(report=fake_report(passed=43, blocked=4))

    def test_run_batch_opens_only_with_plan_and_no_side_effects(self):
        result = batch.run_batch(report=fake_report())
        self.assertEqual(result["gate"], "open")
        self.assertFalse(result["executed"])
        self.assertEqual(result["plan"]["stages"][0], "discover")
        self.assertEqual(result["plan"]["specimens_passed"], 47)
        with self.assertRaises(RuntimeError):
            batch.run_batch(report=fake_report(), execute=True)

    def test_processor_only_called_when_gate_open(self):
        called = []

        def processor(plan):
            called.append(plan)
            return "ok"

        result = batch.run_batch(report=fake_report(), execute=True,
                                 processor=processor)
        self.assertEqual(result["executed"], True)
        self.assertEqual(len(called), 1)


def _samples_available():
    if not specimens.DEFAULT_SAMPLES.is_dir():
        return False
    try:
        import mutagen  # noqa: F401
    except Exception:
        return False
    return (specimens.DEFAULT_SAMPLES / "fce-handbook.pdf").exists()


@unittest.skipUnless(_samples_available(),
                     "authorized local samples / mutagen not present")
class RealSampleAcceptanceTests(unittest.TestCase):
    """End-to-end acceptance on the authorized PDFs (never fabricated)."""

    def test_all_47_specimens_pass_on_authorized_samples(self):
        report = specimens.accept_all()
        self.assertEqual(report["total"], 47)
        self.assertEqual(report["failed"], 0)
        self.assertEqual(report["blocked"], 0)
        self.assertEqual(report["passed"], 47)
        self.assertTrue(report["all_passed"])
        for item in report["specimens"]:
            names = {c["name"] for c in item["checks"]}
            self.assertIn("source_pdf", names)
            self.assertIn("part_pages", names)
            self.assertIn("options", names)
            self.assertTrue(all(c["status"] == specimens.PASSED
                                for c in item["checks"]))
        # the gate opens on the real report
        result = batch.run_batch(report=report)
        self.assertEqual(result["gate"], "open")


if __name__ == "__main__":
    unittest.main()