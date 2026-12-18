import copy
import json
import unittest
from tempfile import TemporaryDirectory
from pathlib import Path

from tools.question_bank import items, spec


def good_record(code="ket", paper=1, part=1):
    """A fully proofread multiple-choice Part: KET reading Part 1."""
    record = items.skeleton("ket", code, paper, part)
    record["source"] = {
        "inventory_path": "KET全套资料/真题1/KET阅读.pdf",
        "sha256": "c" * 64,
        "answer_key_path": "KET全套资料/真题1/KET答案.pdf",
        "pages": [14, 15],
    }
    for item in record["items"]:
        number = item["number"]
        item.update({
            "page": 14,
            "region": [60, 100 + 40 * number, 540, 130 + 40 * number],
            "stem": f"Notice {number}: What does it say?",
            "options": ["A", "B", "C"],
            "accepted": ["A"],
            "proofread": {"result": "passed", "by": "codex",
                          "at": "2026-12-18", "note": ""},
        })
    record["proofread"] = {"status": "passed", "by": "codex",
                           "at": "2026-12-18", "note": ""}
    return record


class SkeletonTest(unittest.TestCase):
    def test_skeleton_shape_matches_part(self):
        record = items.skeleton("pet", "pet3", 3, 2)
        self.assertEqual(len(record["items"]), 6)
        self.assertEqual(record["proofread"]["status"], "pending")

    def test_speaking_skeleton_has_one_task(self):
        record = items.skeleton("fce", "fce", 4, 3)
        self.assertEqual(len(record["items"]), 1)
        self.assertIsNone(record["items"][0]["subjective"])

    def test_pending_skeleton_is_well_shaped_but_unproven(self):
        record = items.skeleton("ket", "ket2", 1, 1)
        self.assertEqual(items.validate_record(record), [])
        coverage = items.coverage("ket", {("ket2", 1, 1): record})
        self.assertEqual(coverage.passed, 0)
        self.assertEqual(coverage.pending, 84)
        self.assertEqual(coverage.invalid, [])

    def test_strict_mode_rejects_empty_evidence(self):
        record = items.skeleton("ket", "ket2", 1, 1)
        problems = items.validate_record(record, strict=True)
        self.assertTrue(any("source.inventory_path" in p for p in problems))
        self.assertTrue(any("page must be" in p for p in problems))


class RecordTest(unittest.TestCase):
    def test_good_record_passes(self):
        self.assertEqual(items.validate_record(good_record()), [])

    def test_accepted_outside_options(self):
        record = good_record()
        record["items"][2]["accepted"] = ["D"]
        problems = items.validate_record(record)
        self.assertTrue(any("not one of ABC" in p for p in problems))

    def test_missing_variant(self):
        record = good_record()
        record["items"][0]["accepted"] = []
        problems = items.validate_record(record)
        self.assertTrue(any("accepted answers are empty" in p for p in problems))

    def test_empty_variant(self):
        record = good_record()
        record["items"][0]["accepted"] = ["A", " "]
        problems = items.validate_record(record)
        self.assertTrue(any("empty accepted variant" in p for p in problems))

    def test_numbering_must_be_contiguous(self):
        record = good_record()
        record["items"][3]["number"] = 9
        problems = items.validate_record(record)
        self.assertTrue(any("is not 4" in p for p in problems))

    def test_passed_requires_every_item_passed(self):
        record = good_record()
        record["items"][5]["proofread"]["result"] = "pending"
        problems = items.validate_record(record)
        self.assertTrue(any("items not passed: q6" in p for p in problems))

    def test_passed_requires_author(self):
        record = good_record()
        record["proofread"]["by"] = ""
        problems = items.validate_record(record)
        self.assertTrue(any("proofread.by is required" in p for p in problems))

    def test_wrong_code(self):
        record = good_record(code="ket9")
        problems = items.validate_record(record)
        self.assertTrue(any("is not a published set" in p for p in problems))

    def test_writing_needs_word_limits(self):
        record = items.skeleton("ket", "ket3", 1, 6)
        record["source"] = {
            "inventory_path": "p.pdf", "sha256": "d" * 64,
            "answer_key_path": "k.pdf", "pages": [30],
        }
        item = record["items"][0]
        item.update({"page": 30, "region": [50, 50, 500, 400],
                     "stem": "Write an email of 25+ words."})
        record["proofread"] = {"status": "passed", "by": "x",
                               "at": "2026-12-18", "note": ""}
        item["proofread"] = {"result": "passed", "by": "x",
                             "at": "2026-12-18", "note": ""}
        problems = items.validate_record(record)
        self.assertTrue(any("subjective requirement is missing" in p
                            for p in problems))
        item["subjective"] = {"min_words": 25, "max_words": None,
                              "requirement": "Email, 25+ words, three points"}
        self.assertEqual(items.validate_record(record), [])

    def test_approximate_writing_target_and_spoken_duration(self):
        from tools.question_bank import spec
        writing = spec.level("pet").papers[1].parts[0]
        speaking = spec.level("pet").papers[3].parts[0]
        check = items._check_subjective
        self.assertFalse(check(writing, dict(requirement="Reply", target_words=100)))
        self.assertTrue(check(writing, dict(requirement="Reply", target_words=0)))
        self.assertTrue(check(writing, dict(requirement="Reply")))
        self.assertFalse(check(speaking, dict(requirement="Talk", seconds=120)))
        self.assertTrue(check(speaking, dict(requirement="Talk")))

    def test_speaking_needs_seconds(self):
        record = items.skeleton("ket", "ket", 3, 2)
        record["source"] = {
            "inventory_path": "p.pdf", "sha256": "d" * 64,
            "answer_key_path": "k.pdf", "pages": [40],
        }
        record["items"][0].update({
            "page": 40, "region": [0, 0, 10, 10],
            "subjective": {"min_words": 1, "requirement": "两个考生讨论"},
            "proofread": {"result": "passed", "by": "x", "at": "2026-12-18",
                          "note": ""},
        })
        record["proofread"] = {"status": "passed", "by": "x",
                               "at": "2026-12-18", "note": ""}
        problems = items.validate_record(record)
        self.assertTrue(any("subjective.seconds" in p for p in problems))


class AudioTest(unittest.TestCase):
    def test_shared_track_must_match_all_questions(self):
        record = self.listening_record()
        track = dict(file="part.mp3", start=0, end=60, duration_sec=60,
                     sha256="a"*64, transcript_sha256="b"*64)
        record["shared_audio"] = track
        for it in record["items"]:
            it["audio"] = None
            it["audio_refs"] = [dict(filename="part.mp3", sha256="a"*64, duration_sec=60)]
        self.assertEqual(items.validate_record(record), [])
        track["end"] = 61
        self.assertTrue(items.validate_record(record))
        track["end"] = 60
        record["items"][2]["audio_refs"][0]["filename"] = "other.mp3"
        self.assertTrue(items.validate_record(record))

    def listening_record(self):
        record = items.skeleton("ket", "ket", 2, 1)
        record["source"] = {
            "inventory_path": "l.pdf", "sha256": "e" * 64,
            "answer_key_path": "lk.pdf", "pages": [50],
        }
        for index, item in enumerate(record["items"]):
            item.update({
                "page": 50,
                "region": [50, 50 + 30 * index, 500, 75 + 30 * index],
                "options": ["A", "B", "C"],
                "accepted": ["B"],
                "audio": {"file": "ket-listening-1.mp3",
                          "start": 10 * index, "end": 10 * index + 9},
                "proofread": {"result": "passed", "by": "x",
                              "at": "2026-12-18", "note": ""},
            })
        record["proofread"] = {"status": "passed", "by": "x",
                               "at": "2026-12-18", "note": ""}
        return record

    def test_ordered_tracks_pass(self):
        self.assertEqual(items.validate_record(self.listening_record()), [])

    def test_overlap_is_rejected(self):
        record = self.listening_record()
        record["items"][2]["audio"]["start"] = 12
        problems = items.validate_record(record)
        self.assertTrue(any("starts before the previous item ends" in p
                            for p in problems))

    def test_backwards_range(self):
        record = self.listening_record()
        record["items"][1]["audio"]["end"] = 5
        problems = items.validate_record(record)
        self.assertTrue(any("audio.end is not after" in p for p in problems))


class CoverageTest(unittest.TestCase):
    def test_coverage_counts_pending_and_passed(self):
        records = {("ket", 1, 1): good_record()}
        coverage = items.coverage("ket", records)
        self.assertEqual(coverage.parts, 14)
        self.assertEqual(coverage.records_total, 84)
        self.assertEqual(coverage.passed, 1)
        self.assertEqual(coverage.pending, 83)
        self.assertEqual(coverage.types_passed, 0)
        self.assertFalse(coverage.complete)

    def test_invalid_record_is_reported(self):
        broken = good_record()
        broken["items"][0]["region"] = [0, 0, 0, 0]
        coverage = items.coverage("ket", {("ket", 1, 1): broken})
        self.assertEqual(len(coverage.invalid), 1)
        self.assertEqual(coverage.passed, 0)

    def test_load_and_write_roundtrip(self):
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            written = items.write_skeletons(folder, "fce")
            self.assertEqual(written, 68)
            self.assertEqual(items.write_skeletons(folder, "fce"), 0)
            records = items.load_records(folder)
            self.assertEqual(len(records), 68)
            sample = json.loads(
                (folder / items.filename("fce4", 2, 1)).read_text(encoding="utf-8"))
            self.assertEqual(sample["part"], 1)
            self.assertEqual(len(sample["items"]), 1)


if __name__ == "__main__":
    unittest.main()
