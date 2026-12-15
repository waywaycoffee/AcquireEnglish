import tempfile
import unittest
from collections import Counter
from pathlib import Path

from tools.corpus import chunk_factory as f
from tools.corpus import chunk_preview as preview


class ReviewBatch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.root = Path(tmp.name)
        cls.queue, _ = f.scan(cls.root)
        cls.approved = list(f.jsonl(f.CONFIG / "reviewed.jsonl"))
        cls.drafts = list(preview.read_cards(preview.BATCH))

    def test_review_does_not_change_release(self):
        base = f.compile_book(self.queue, self.approved)
        book, extra = preview.build(self.queue, self.approved, self.drafts)
        self.assertEqual(
            Counter(w["topic"] for w in extra), {"校园": 82, "家庭": 82, "出行": 82}
        )
        self.assertEqual(len(book["words"]), 270)
        self.assertEqual([w for w in book["words"] if w not in extra], base["words"])
        self.assertEqual(f.compile_book(self.queue, self.approved + self.drafts), base)
        self.assertTrue(book["reviewOnly"])
        with self.assertRaisesRegex(ValueError, "review-only"):
            f.publish(self.root, book, self.root / "release")
        self.assertFalse((self.root / "release").exists())

    def test_malformed_repeated_and_unsupported(self):
        first = self.drafts[0]
        for cards in [
            [first, first],
            [dict(first, status="approved")],
            [dict(first, phrase="not evidenced")],
            [dict(first, line="[Invalid]")],
        ]:
            with self.assertRaises(ValueError):
                preview.build(self.queue, self.approved, cards)

    def test_order_is_not_identity(self):
        a, _ = preview.build(self.queue, self.approved, self.drafts)
        b, _ = preview.build(self.queue, self.approved, reversed(self.drafts))
        self.assertEqual(a, b)
