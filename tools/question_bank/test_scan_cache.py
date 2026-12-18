import unittest
from unittest.mock import patch
from pathlib import Path
import json

from tools.question_bank.scan_cache import layout, load_review_pages


class ScanCacheTests(unittest.TestCase):
    def setUp(self):
        self.row = dict(page=1, width=100, height=120, text="Part 1", words=[
            [25, 10, 29, 20, "1", 0, 0, 1],
            [3, 10, 22, 20, "Part", 0, 0, 0],
        ])

    def test_line_order_and_token_boxes(self):
        line, = layout(self.row, 1).lines
        self.assertEqual(line.text, "Part 1")
        self.assertEqual(line.bbox, (3, 10, 29, 20))
        self.assertEqual(line.tokens[1], ("1", 25, 10, 29, 20))

    def test_clip_to_page_and_warn(self):
        self.row["words"][0][2] = 142
        with self.assertWarns(UserWarning):
            self.assertEqual(layout(self.row, 1).lines[0].bbox[2], 100)

    def test_invalid_coordinates_and_wrong_page(self):
        with self.assertRaises(ValueError):
            layout(self.row, 2)
        self.row["words"][0][0] = float("nan")
        with self.assertRaises(ValueError):
            layout(self.row, 1)

    def test_reject_mismatched_digest(self):
        with patch("tools.question_bank.scan_cache.digest", return_value="a" * 64), \
                patch.object(Path, "read_text", return_value=json.dumps({"sha256": "b" * 64})):
            with self.assertRaisesRegex(ValueError, "different source"):
                load_review_pages("sample.pdf", "cache")

    def test_merge_same_row_fragments_and_normalize_option_label(self):
        row = dict(page=1, width=300, height=200, text="", words=[
            [10, 50, 18, 60, "A_", 0, 0, 0],
            [31, 50, 120, 60, "They have been there.", 0, 1, 1],
            [10, 80, 18, 90, "B_", 0, 2, 2],
            [31, 80, 100, 90, "Second option.", 0, 3, 3],
        ])
        page = layout(row, 1)
        self.assertEqual(len(page.lines), 2)
        self.assertEqual(page.lines[0].text, "A They have been there.")
        self.assertEqual(page.lines[0].bbox[0], 10)
        self.assertEqual(page.lines[1].text, "B Second option.")

    def test_rotation_180_reverses_word_coordinates(self):
        from tools.question_bank.scan_cache import _display_words
        words = [[10, 20, 30, 40, "x", 0, 0, 0]]
        out = _display_words({"width": 100, "height": 80, "words": words}, 180)
        self.assertEqual(out[0][:4], [70, 40, 90, 60])
