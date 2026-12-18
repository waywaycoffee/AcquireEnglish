"""Tests for the batch processor and SQLite question-bank store."""
from __future__ import annotations

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from tools.question_bank import bank_store, batch, batch_processor, specimens


def _fake_report(passed=47, failed=0, blocked=0, total=47):
    return {"total": total, "passed": passed, "failed": failed,
            "blocked": blocked, "specimens": []}


def _sample_question(number, audio_refs=None):
    return {
        "number": number,
        "stem": f"Question {number} stem",
        "stem_kind": "text",
        "options": {"A": "one", "B": "two", "C": "three"},
        "options_kind": "text",
        "answer_raw": "B",
        "answer_variants": ["B"],
        "page": 2,
        "bbox": [10.0, 20.0, 30.0, 40.0],
        "audio_refs": audio_refs or [],
    }


def _sample_parts(audio_refs=None):
    objective = {
        "part_no": 1,
        "mode": 3,
        "heading": "Part 1",
        "pages": [2],
        "choices": 3,
        "word_limit": None,
        "heading_minutes": None,
        "material_text": "Shared material text for the part.",
        "material_pages": [{"page": 2, "width": 595, "height": 842,
                            "text": "Shared material text for the part."}],
        "subjective": None,
        "questions": [_sample_question(1, audio_refs)],
    }
    subjective = {
        "part_no": 2,
        "mode": -1,
        "heading": "Part 2",
        "pages": [3],
        "choices": 0,
        "word_limit": {"min": 25, "max": None, "text": "Write 25+ words."},
        "heading_minutes": None,
        "material_text": "Write an email inviting your friend.",
        "material_pages": [{"page": 3, "width": 595, "height": 842,
                            "text": "Write an email inviting your friend."}],
        "subjective": {
            "kind": "writing",
            "requirement": "Write an email inviting your friend.",
            "word_limit": {"min": 25, "max": None,
                           "text": "Write 25+ words."},
            "minutes": None,
            "prompt_pages": [3],
            "prompt_text": "Write an email inviting your friend.",
        },
        "questions": [],
    }
    return [objective, subjective]


class DiscoverTests(unittest.TestCase):
    def test_discover_classifies_target_sets_and_duplicates(self):
        rows = [
            ["KET/ket-reading.pdf", 100],
            ["KET/ket-reading.pdf", 100],
            ["PET/pet3-audio00.mp3", 200],
            ["Other/video.mp4", 300],
            ["KET/ket2-reading.pdf", 400],
        ]
        cands = batch_processor.discover(rows)
        self.assertEqual(cands[0].level, "ket")
        self.assertTrue(cands[0].in_scope)
        self.assertEqual(cands[1].duplicate_of, "KET/ket-reading.pdf")
        self.assertTrue(cands[2].in_scope)
        self.assertEqual(cands[2].role, "listening")
        self.assertFalse(cands[3].in_scope)
        self.assertTrue(cands[4].in_scope)

    def test_ket2_is_not_confused_with_ket(self):
        self.assertEqual(batch_processor._level_of("x/ket2-reading.pdf"), "ket")
        cands = batch_processor.discover([["x/ket2-reading.pdf", 1]])
        self.assertEqual(cands[0].path, "x/ket2-reading.pdf")
        self.assertTrue(cands[0].in_scope)

    def test_dedup_keeps_first(self):
        cands = batch_processor.discover([
            ["a/ket-reading.pdf", 10], ["b/ket-reading.pdf", 10]])
        self.assertEqual(cands[0].duplicate_of, "")
        self.assertEqual(cands[1].duplicate_of, "a/ket-reading.pdf")


class GateAndDryRunTests(unittest.TestCase):
    def test_dry_run_does_not_create_db_or_cache(self):
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            samples = td / "samples"
            samples.mkdir()
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=samples,
                db_path=td / "work" / "bank.sqlite")
            out = proc.run(_fake_report(), execute=False)
            self.assertTrue(out["dry_run"])
            self.assertEqual(out["totals"]["papers_ingested"], 0)
            self.assertFalse((td / "work" / "bank.sqlite").exists())

    def test_gate_blocked_prevents_ingest(self):
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            samples = td / "samples"
            samples.mkdir()
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=samples,
                db_path=td / "work" / "bank.sqlite")
            with self.assertRaises(batch.BatchBlocked):
                proc.run(_fake_report(passed=46, failed=1), execute=True)
            self.assertFalse((td / "work" / "bank.sqlite").exists())


class BankStoreTests(unittest.TestCase):
    def test_ingest_roundtrip_and_readback(self):
        with tempfile.TemporaryDirectory() as td:
            conn = bank_store.connect(Path(td) / "bank.sqlite")
            try:
                bank_store.register_source(
                    conn, path="KET/ket-reading.pdf", sha256="a" * 64,
                    size=10, kind="pdf", pages=3, has_text_layer=True)
                bank_store.register_media(
                    conn, sha256="b" * 64, kind="audio", filename="ket-audio.mp3",
                    size=20, duration_sec=60.0)
                refs = [{"sha256": "b" * 64, "filename": "ket-audio.mp3",
                         "duration_sec": 60.0, "size": 20}]
                result = bank_store.ingest_paper(
                    conn, code="ket", level="ket", role="reading",
                    name="A2 Key 1", minutes=60,
                    source_pdf_path="KET/ket-reading.pdf",
                    source_pdf_sha256="a" * 64, transcript={},
                    parts=_sample_parts(refs))
                self.assertTrue(result["read_back_verified"])
                self.assertEqual(result["parts"], 2)
                self.assertEqual(result["questions"], 1)
                self.assertEqual(result["subjective_tasks"], 1)
                self.assertEqual(result["audio_links"], 1)
                stored = bank_store.fetch_paper(conn, "ket", "reading")
                self.assertIsNotNone(stored)
                self.assertEqual(stored["parts"][0]["questions"][0]["stem"],
                                 "Question 1 stem")
                self.assertEqual(
                    stored["parts"][0]["questions"][0]["options"],
                    {"A": "one", "B": "two", "C": "three"})
                self.assertEqual(
                    stored["parts"][1]["subjective"]["kind"], "writing")
                stats = bank_store.stats(conn)
                self.assertEqual(stats["papers"], 1)
                self.assertEqual(stats["questions"], 1)
                self.assertEqual(stats["subjective_tasks"], 1)
                self.assertEqual(stats["audio_links"], 1)
            finally:
                conn.close()

    def test_readback_failure_rolls_back_atomically(self):
        with tempfile.TemporaryDirectory() as td:
            conn = bank_store.connect(Path(td) / "bank.sqlite")
            try:
                # Audio reference points to a media row that was never written:
                # the read-back check must fail and roll back the whole paper.
                bad_ref = [{"sha256": "c" * 64, "filename": "missing.mp3",
                            "duration_sec": 10.0, "size": 5}]
                with self.assertRaises((ValueError, sqlite3.IntegrityError)):
                    bank_store.ingest_paper(
                        conn, code="ket", level="ket", role="listening",
                        name="A2 Key 1", minutes=30,
                        source_pdf_path="KET/ket-listening.pdf",
                        source_pdf_sha256="d" * 64, transcript={},
                        parts=_sample_parts(bad_ref))
                stats = bank_store.stats(conn)
                self.assertEqual(stats["papers"], 0)
                self.assertEqual(stats["parts"], 0)
                self.assertEqual(stats["questions"], 0)
            finally:
                conn.close()

    def test_answer_matching_accepts_fce_part4_line_breaks(self):
        ok, variants = batch_processor._answer_matches(
            "have not seen Dan for/have not seen Dan in",
            "have not/haven\u2019t seen | | Dan/him/her for/in")
        self.assertTrue(ok)
        self.assertTrue(any("have not seen Dan for" == v for v in variants))
        ok2, _ = batch_processor._answer_matches(
            "a good idea to go", "a bad idea | to stay")
        self.assertFalse(ok2)


class ScannedRoutingTests(unittest.TestCase):
    def test_scanned_pdf_without_ocr_cache_routed_to_review(self):
        try:
            import pymupdf
        except Exception:
            self.skipTest("pymupdf not installed")
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            samples = td / "samples"
            samples.mkdir()
            for role in ("reading", "listening", "speaking"):
                doc = pymupdf.open()
                doc.new_page()
                doc.save(samples / f"ket-{role}.pdf")
                doc.close()
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=samples,
                db_path=td / "work" / "bank.sqlite")
            out = proc.run(_fake_report(), execute=True, limit=1)
            self.assertEqual(out["totals"]["papers_ingested"], 0)
            self.assertEqual(out["totals"]["sets_blocked"], 1)
            self.assertTrue(any(
                r["reason"] == "ocr_cache_missing"
                for r in out["review"]))
            self.assertEqual(out["db_stats"]["papers"], 0)
            self.assertGreaterEqual(out["db_stats"]["review_open"], 1)

    def test_scanned_pdf_with_wrong_ocr_cache_blocks(self):
        try:
            import pymupdf
        except Exception:
            self.skipTest("pymupdf not installed")
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            samples = td / "samples"
            cache = td / "ocr_help"
            samples.mkdir()
            cache.mkdir()
            for role in ("reading", "listening", "speaking"):
                doc = pymupdf.open()
                doc.new_page()
                doc.save(samples / f"ket-{role}.pdf")
                doc.close()
            # A cache file with a mismatched source digest must never be used.
            (cache / "ket-reading.pdf.json").write_text(json.dumps({
                "source": "ket-reading.pdf", "sha256": "0" * 64,
                "pages": [{"page": 1, "width": 595, "height": 842,
                           "text": "", "words": []}],
            }), encoding="utf-8")
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=samples,
                ocr_cache_dir=cache,
                db_path=td / "work" / "bank.sqlite")
            out = proc.run(_fake_report(), execute=True, limit=1)
            self.assertEqual(out["totals"]["papers_ingested"], 0)
            self.assertEqual(out["totals"]["sets_blocked"], 1)
            self.assertTrue(any(
                r["reason"] == "ocr_cache_missing"
                for r in out["review"]))
            self.assertEqual(out["db_stats"]["papers"], 0)

    def test_missing_sources_route_to_review(self):
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            samples = td / "samples"
            samples.mkdir()
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=samples,
                db_path=td / "work" / "bank.sqlite")
            out = proc.run(_fake_report(), execute=True, limit=1)
            self.assertEqual(out["totals"]["papers_ingested"], 0)
            self.assertTrue(any(
                r["reason"] == "missing_source" for r in out["review"]))


class RealBatchTests(unittest.TestCase):
    SAMPLES = Path(__file__).resolve().parents[2] / ".tmp" / "cambridge" / "samples"
    REPORT = (Path(__file__).resolve().parents[2] / ".tmp" / "cambridge" /
              "acceptance" / "specimens_report.json")

    def test_real_batch_ingests_electronic_and_scanned(self):
        if not self.SAMPLES.exists():
            self.skipTest("authorized samples cache not present")
        try:
            import pymupdf  # noqa: F401
            import mutagen  # noqa: F401
        except Exception:
            self.skipTest("pymupdf/mutagen not installed")
        ocr_cache = self.SAMPLES.parent / "ocr_help"
        if not ocr_cache.exists():
            self.skipTest("offline OCR cache not present")
        report = None
        if self.REPORT.exists():
            report = json.loads(self.REPORT.read_text(encoding="utf-8"))
            if report.get("passed") != 47:
                report = None
        if report is None:
            report = specimens.accept_all(self.SAMPLES)
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            proc = batch_processor.PipelineProcessor(
                td / "work", samples_dir=self.SAMPLES,
                ocr_cache_dir=ocr_cache,
                db_path=td / "work" / "bank.sqlite")
            out = proc.run(report, execute=True)
            totals = out["totals"]
            self.assertEqual(totals["sets_complete"], 16)
            self.assertEqual(totals["sets_blocked"], 0)
            self.assertEqual(totals["papers_ingested"], 58)
            self.assertEqual(totals["parts_ingested"], 248)
            self.assertEqual(totals["questions_ingested"], 1000)
            self.assertEqual(totals["subjective_ingested"], 84)
            self.assertEqual(totals["audio_questions_ingested"], 420)
            stats = out["db_stats"]
            self.assertEqual(stats["papers"], 58)
            self.assertEqual(stats["parts"], 248)
            self.assertEqual(stats["questions"], 1000)
            self.assertEqual(stats["subjective_tasks"], 84)
            self.assertEqual(stats["audio_links"], 420)
            self.assertEqual(stats["questions_with_audio"], 420)
            self.assertGreaterEqual(stats["review_open"], 100)
            self.assertFalse(any(
                r["reason"] == "scanned_no_text_layer" for r in out["review"]))
            conn = bank_store.connect(td / "work" / "bank.sqlite")
            try:
                paper = bank_store.fetch_paper(conn, "fce4", "reading")
                self.assertEqual(len(paper["parts"]), 7)
                p1 = paper["parts"][0]
                from tools.cambridge import papers
                expected_key = papers.definition("fce4")[2][0][0][2][0]
                self.assertEqual(
                    p1["questions"][0]["answer_variants"], [expected_key])
                self.assertTrue(p1["questions"][0]["stem"])
                self.assertEqual(len(bank_store.fetch_paper(
                    conn, "fce2", "reading")["parts"][3]["questions"]), 6)

                # Scanned branch: original PDF physical page and text options.
                ket3 = bank_store.fetch_paper(conn, "ket3", "reading")
                part3 = ket3["parts"][2]
                q15 = next(q for q in part3["questions"] if q["number"] == 15)
                self.assertEqual(q15["page"], 6)
                self.assertIn("Hollywood Walk of Fame", q15["stem"])
                self.assertIn("too crowded", q15["options"]["A"])
                self.assertIn("hotel room", q15["options"]["C"])
                self.assertEqual(q15["options_kind"], "text")
                # KET4 listening answer-key page offset (keys PDF page 5).
                ket4 = bank_store.fetch_paper(conn, "ket4", "listening")
                self.assertEqual(ket4["transcript"]["pages"][0], 5)
                self.assertTrue(ket4["transcript"]["text"])
                self.assertEqual(len(ket4["source_pdf_sha256"]), 64)
                # PET combined booklet: roles map back to the same reading PDF.
                pet3_w = bank_store.fetch_paper(conn, "pet3", "writing")
                pet3_r = bank_store.fetch_paper(conn, "pet3", "reading")
                src_paths = dict(conn.execute(
                    "SELECT role, source_pdf_path FROM papers "
                    "WHERE code='pet3'").fetchall())
                self.assertEqual(src_paths["writing"], src_paths["reading"])
                self.assertEqual(src_paths["listening"], src_paths["reading"])
                self.assertTrue(src_paths["reading"].endswith(".pdf"))
                self.assertIn("PET3", src_paths["reading"])
                self.assertTrue(pet3_w["parts"][0]["subjective"]["requirement"])
                self.assertTrue(pet3_w["parts"][0]["subjective"]["prompt_text"])
            finally:
                conn.close()
            ver = json.loads((td / "work" / "ocr_verification.json")
                             .read_text(encoding="utf-8"))
            self.assertEqual(len(ver), 8)
            self.assertEqual(ver["ket4"]["key_evidence"]["reading"]["key_pages"],
                             [2])
            self.assertEqual(ver["ket4"]["key_evidence"]["listening"]["key_pages"],
                             [5])
            self.assertEqual(ver["pet3"]["key_evidence"]["reading"]["key_pages"],
                             [1])
            self.assertEqual(ver["pet3"]["key_evidence"]["listening"]["key_pages"],
                             [8])
            # Resume is idempotent: complete sets are skipped, DB does not grow.
            proc2 = batch_processor.PipelineProcessor(
                td / "work", samples_dir=self.SAMPLES,
                ocr_cache_dir=ocr_cache,
                db_path=td / "work" / "bank.sqlite")
            out2 = proc2.run(report, execute=True)
            self.assertEqual(out2["db_stats"]["papers"], 58)
            self.assertEqual(out2["db_stats"]["questions"], 1000)


if __name__ == "__main__":
    unittest.main()