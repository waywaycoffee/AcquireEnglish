"""Regression cases for the offline RAZ course OCR pipeline."""

import io
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch

from PIL import Image

from app.services import tapbook_course_ocr as ocr


def _tsv(*lines):
    # Tesseract combines captions, page numbers and story text in reading order.
    rows = ["level\tblock_num\tpar_num\tline_num\ttop\theight\tconf\ttext",
            "1\t0\t0\t0\t0\t1800\t-1\t"]
    for i, (top, height, confidence, text) in enumerate(lines):
        rows.extend(f"5\t1\t1\t{i}\t{top}\t{height}\t{confidence}\t{w}" for w in text.split())
    return "\n".join(rows)


class CourseOcrTest(TestCase):
    def test_photo_slogans_caption_and_footer_are_not_read_aloud(self):
        page = _tsv(
            (360, 64, 93, "ORAV LOBAATTN OBAVEA ARAMA"),
            (390, 65, 92, "OROBAMAOBAMA nASOBAMA ERRYA KARDE OBAMA"),
            (1093, 29, 96, "Barack giving an important speech"),
            (1182, 40, 95, "Barack made a big speech in 2004."),
            (1258, 39, 96, "He asked all Americans"),
            (1330, 39, 95, "to work together."),
            (1676, 18, 88, "Barack Obama ¢ Level K 13"),
        )
        self.assertEqual(ocr._clean(page, "Barack Obama"),
                         "Barack made a big speech in 2004. He asked all Americans to work together.")

    def test_non_story_pages_excluded_even_when_they_contain_full_sentences(self):
        for label in ["Illustrated by Darcy Tom", "Correlation", "© Learning A-Z",
                      "Glossary", "Table of Contents", "Words to Know", "Photo Credits"]:
            with self.subTest(label=label):
                page = _tsv((140, 55, 96, "This book is about a clown."), (1510, 20, 91, label))
                self.assertEqual(ocr._clean(page, "A Clown Face"), "")

    def test_keep_only_the_complete_body_sentences_and_no_heading(self):
        page = _tsv((105, 42, 96, "The Fox and the Stork"),
                    (200, 36, 95, "The fox had the stork over"),
                    (270, 35, 96, "to eat soup. The fox put it"),
                    (345, 35, 37, "onto a poor OCR line."),
                    (440, 39, 96, "The stork went hungry."),
                    (580, 35, 96, "Do You"),
                    (620, 35, 96, "Know?"),
                    (680, 30, 96, "This is a fun fact."))
        self.assertEqual(ocr._clean(page, "Aesop's Fables"),
                         "The fox had the stork over to eat soup. The stork went hungry.")

    def test_recognizer_limits_cost_and_image_size(self):
        source = io.BytesIO()
        Image.new("RGB", (4000, 2588), "white").save(source, format="JPEG")
        with patch.object(subprocess, "run") as call:
            call.return_value.stdout = b"tsv"
            self.assertEqual(ocr._recognize(source.getvalue()), "tsv")
        args, kwargs = call.call_args
        self.assertEqual(args[0][:3], ["tesseract", "stdin", "stdout"])
        self.assertEqual(kwargs["env"]["OMP_THREAD_LIMIT"], "1")
        self.assertGreater(kwargs["timeout"], 0)
        with Image.open(io.BytesIO(kwargs["input"])) as resized:
            self.assertEqual((resized.mode, resized.width), ("L", 1800))

    def test_cache_keeps_page_identity_and_existing_text_and_retries_missing_images(self):
        with TemporaryDirectory() as root, patch.object(ocr.vision, "_read_image") as read, \
                patch.object(ocr, "_recognize") as recognize:
            directory = Path(root) / "raz-f-a-clown-face"
            cache = Path(root) / "cache"
            book = {"title": "A Clown Face", "source_sha256": "a",
                    "pages": [{"image": "trusted.jpg"}, {"image": "v3/4.jpg"},
                              {"image": "end.jpg"}, {"image": "../wrong.jpg"}]}
            pages = ["Existing text.", "", "", ""]
            body = "First, she puts on white face paint."
            read.side_effect = [None, b"credits", b"page", b"replacement"]
            recognize.side_effect = [_tsv((200, 32, 96, "Illustrated by Darcy Tom")),
                                     _tsv((840, 54, 95, body)), _tsv((840, 54, 95, "She runs away."))]
            self.assertEqual(ocr.supplement(directory, book, pages, cache), pages)
            got = ocr.supplement(directory, book, pages, cache)
            self.assertEqual(got, ["Existing text.", body, "", ""])
            self.assertEqual(pages[1], "")
            self.assertEqual(ocr.supplement(directory, book, pages, cache), got)
            book["pages"][1]["image"] = "v4/4.jpg"
            self.assertEqual(ocr.supplement(directory, book, pages, cache)[1], "She runs away.")
            self.assertEqual([args[0][1] for args in read.call_args_list],
                             ["v3/4.jpg", "end.jpg", "v3/4.jpg", "v4/4.jpg"])

    def test_long_raz_books_never_recover_the_cover_or_title_page(self):
        with TemporaryDirectory() as root, patch.object(ocr.vision, "_read_image") as read:
            book = {"pages": [{"image": f"page-{i}.jpg"} for i in range(7)]}
            pages = ["", ""] + ["Already verified."] * 5
            got = ocr.supplement(Path(root) / "raz-book", book, pages, Path(root) / "cache")
            self.assertEqual(got, pages)
            read.assert_not_called()

    def test_failed_ocr_does_not_prevent_other_pages_or_poison_cache(self):
        with TemporaryDirectory() as root, patch.object(ocr.vision, "_read_image", return_value=b"jpg"), \
                patch.object(ocr, "_recognize") as recognize:
            directory = Path(root) / "raz-sample"
            cache = Path(root) / "cache"
            book = {"pages": [{"image": "a.jpg"}, {"image": "b.jpg"}]}
            valid = _tsv((800, 36, 96, "Here is the dog."))
            recognize.side_effect = [subprocess.TimeoutExpired("tesseract", 20), valid, valid]
            self.assertEqual(ocr.supplement(directory, book, ["", ""], cache), ["", "Here is the dog."])
            self.assertEqual(ocr.supplement(directory, book, ["", ""], cache), ["Here is the dog."] * 2)
            self.assertEqual(recognize.call_count, 3)
