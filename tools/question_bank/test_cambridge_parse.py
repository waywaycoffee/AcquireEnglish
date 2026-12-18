"""Unit tests for the deterministic Cambridge parser (synthetic layouts)."""

import unittest

from tools.question_bank import cambridge_parse as cp
from tools.question_bank import ocr_backend
from tools.question_bank import extractor


class ClozeTests(unittest.TestCase):
    def test_answer_key_footer_is_not_part_of_last_answer(self):
        lines = [("Part 7", 10), ("52", 20), ("D", 30),
                 ("READING AND USE OF ENGLISH | SAMPLE 2", 40), ("EXAM", 50)]
        self.assertEqual(cp.parse_answer_keys([page(1, lines)]), {7: {52: "D"}})

    def test_table_preserves_question_numbers(self):
        lines = [("12", 10)]
        for n in (19, 20):
            row = [str(n), "A", f"a{n}", "B", f"b{n}", "C", f"c{n}"]
            lines.extend((word, n * 20, i * 50) for i, word in enumerate(row))
        self.assertEqual(extractor._question_option_tables([page(1, lines)], [1], 3),
                         {n: {"A": f"a{n}", "B": f"b{n}", "C": f"c{n}"}
                          for n in (19, 20)})

    def test_only_target_marker_is_blank(self):
        pg = page(1, [("An (0) ... example (1) ... here", 30)])
        loc = cp.QuestionLocation(1, 1, (50, 30, 200, 40))
        self.assertEqual(extractor._context_around_marker([pg], loc),
                         "An (0) ... example ______ here")


def page(no, lines, width=595.0, height=842.0, source="text"):
    """Build a PageLayout from (text, y) or (text, y, x) triples."""
    from tools.question_bank.cambridge_parse import Block, Line, PageLayout

    built = []
    plain = []
    for item in lines:
        text, y = item[0], item[1]
        x0 = item[2] if len(item) > 2 else 50.0
        toks = []
        x = x0
        for tok in text.split():
            w = max(6.0, 5.0 * len(tok))
            toks.append((tok, x, y, x + w, y + 10.0))
            x += w + 4.0
        bbox = (toks[0][1], y, toks[-1][3], y + 10.0)
        built.append(Line(no, bbox, text, tuple(toks)))
        plain.append(text)
    return PageLayout(no, width, height, "\n".join(plain),
                      [Block(no, ln.bbox, ln.text) for ln in built],
                      built, source=source)


class PartSpanTests(unittest.TestCase):
    def test_heading_glyph_and_private_use_separator(self):
        pages = [
            page(1, [("Cover", 100)]),
            page(2, [("Reading and Use of English \uf09f Part 5", 62),
                     ("Questions 31 – 36", 100)]),
            page(3, [("text", 100)]),
            page(4, [("Listening \uf09f Part 1", 62),
                     ("Questions 1 – 8", 100)]),
        ]
        spans = cp.part_spans(pages)
        self.assertEqual(spans[5], [2, 3])
        self.assertEqual(spans[1], [4])

    def test_parts_and_together_on_one_page(self):
        pages = [
            page(1, [("Contents", 20), ("Part 1", 60), ("Part 2", 80)]),
            page(2, [("Part 1 (2 minutes)", 60)]),
            page(3, [("Part 2 (4 minutes)", 60)]),
            page(4, [("Parts 3 and 4 (6 minutes)", 60)]),
            page(5, [("prompt text still part four", 100)]),
        ]
        spans = cp.part_spans(pages)
        self.assertEqual(spans[1], [2])
        self.assertEqual(spans[2], [3])
        self.assertEqual(spans[3], [4, 5])
        self.assertEqual(spans[4], [4, 5])

    def test_blank_trailing_page_trimmed(self):
        pages = [
            page(1, [("Part 1", 60), ("Questions 1 – 3", 90)]),
            page(2, [("12 BLANK PAGE", 60)]),
        ]
        self.assertEqual(cp.part_spans(pages)[1], [1])


class QuestionNumberTests(unittest.TestCase):
    def test_range_single_and_parenthesised_range(self):
        pages = [page(1, [("Questions 1 – 8", 100)])]
        self.assertEqual(cp.question_numbers(pages, [1]), list(range(1, 9)))
        pages = [page(1, [("Question 32", 100)])]
        self.assertEqual(cp.question_numbers(pages, [1]), [32])
        pages = [page(1, [("each gap (37 – 42).", 100)])]
        self.assertEqual(cp.question_numbers(pages, [1]), list(range(37, 43)))

    def test_locate_inline_parentheses_and_x_markers(self):
        pages = [page(1, [
            ("1", 120),
            ("4", 200),
            ("went to (25) .... then left", 300),
            ("want to (28) ... or (29) ... tennis.", 340),
            ("around objects. x37xxxx He realised", 420),
            ("next line 42 x xx", 460),
        ])]
        locs = cp.locate_questions(pages, [1], [1, 4, 25, 28, 29, 37, 42])
        self.assertEqual(set(locs), {1, 4, 25, 28, 29, 37, 42})
        self.assertEqual(locs[28].bbox[0], next(
            t[1] for t in pages[0].lines[3].tokens if t[0] == "(28)"))

    def test_page_number_at_top_center_not_anchor(self):
        pages = [page(1, [("2", 60, 295), ("2", 120, 50)])]
        locs = cp.locate_questions(pages, [1], [2])
        self.assertEqual(locs[2].bbox[1], 120)


class ChoiceDetectionTests(unittest.TestCase):
    def test_per_question_options(self):
        pages = [page(1, [
            ("1 Which?", 100),
            ("A one", 130), ("B two", 150), ("C three", 170),
            ("2 Where?", 220),
            ("A one", 250), ("B two", 270), ("C three", 290),
        ])]
        locs = cp.locate_questions(pages, [1], [1, 2])
        self.assertEqual(cp.detect_choices(pages, [1], locs), 3)

    def test_part_level_option_bank(self):
        pages = [page(1, [
            ("1 Match this", 100), ("2 Match that", 200),
            ("A Adam", 300), ("B Beth", 320), ("C Carl", 340),
            ("D Dan", 360), ("E Eve", 380), ("F Finn", 400),
            ("G Gina", 420), ("H Hugo", 440),
        ])]
        locs = cp.locate_questions(pages, [1], [1, 2])
        self.assertEqual(cp.detect_choices(pages, [1], locs), 8)

    def test_instruction_range_fallback(self):
        pages = [page(1, [
            ("1 Choose from (A – G)", 100), ("2 Choose from (A – G)", 200),
        ])]
        locs = cp.locate_questions(pages, [1], [1, 2])
        self.assertEqual(cp.detect_choices(pages, [1], locs), 7)

    def test_gap_fill_has_no_choices(self):
        pages = [page(1, [
            ("9", 100), ("A story about a camel (9) ....", 120),
            ("10", 200), ("A second paragraph (10) ....", 220),
        ])]
        locs = cp.locate_questions(pages, [1], [9, 10])
        self.assertEqual(cp.detect_choices(pages, [1], locs), 0)


class WordLimitAndTimingTests(unittest.TestCase):
    def test_word_limit_variants(self):
        cases = [
            ("Write 25 words or more.", 25, None),
            ("Write 35 words or more.", 35, None),
            ("Write your answer in about 100 words on the answer sheet.",
             100, None),
            ("Write your answer in 140 – 190 words in an appropriate style",
             140, 190),
        ]
        for text, lo, hi in cases:
            pages = [page(1, [(text, 100)])]
            got = cp.parse_word_limit(pages, [1])
            self.assertEqual((got["min"], got["max"]), (lo, hi), text)

    def test_heading_minutes(self):
        self.assertEqual(cp.parse_heading_minutes("Part 1 (3-4 minutes)"),
                         [3, 4])
        self.assertEqual(cp.parse_heading_minutes("Parts 3 and 4  (6 minutes)"),
                         [6])
        self.assertEqual(
            cp.parse_heading_minutes("Part 1",
                                     "Part 1\n2 minutes (3 minutes for groups of three)"),
            [2])


class AnswerKeyTests(unittest.TestCase):
    def test_numeric_answers_do_not_become_question_numbers(self):
        pages = [page(1, [
            ("Part 1", 50), ("KEY", 70),
            ("1", 90), ("A", 100), ("2", 110), ("C", 120),
            ("Part 2", 200), ("KEY", 220),
            ("6", 240), ("August", 250), ("7", 260), ("19", 270),
            ("8", 280), ("drive", 290), ("9", 300), ("65", 310),
            ("10", 320), ("photograph", 330),
        ])]
        keys = cp.parse_answer_keys(pages)
        self.assertEqual(keys[1], {1: "A", 2: "C"})
        self.assertEqual(keys[2][6], "August")
        self.assertEqual(keys[2][7], "19")
        self.assertEqual(keys[2][9], "65")
        self.assertEqual(keys[2][10], "photograph")

    def test_headers_reset_between_pages_and_footnote_skipped(self):
        pages = [
            page(1, [("Part 1", 20), ("1", 30), ("B", 40),
                     ("EXAM", 50), ("PAPER", 60)]),
            page(2, [("EXAM", 10), ("PAPER", 20), ("Part 1", 30),
                     ("1", 40), ("A", 50),
                     ("In Part 2, bracketed words do not have to appear.", 60)]),
        ]
        keys = cp.parse_answer_keys(pages)
        self.assertEqual(keys[1][1], "A")

    def test_fce_section_filter_ignores_writing_scripts(self):
        pages = [
            page(1, [("READING AND USE OF ENGLISH | ANSWER KEY", 10),
                     ("Part 1", 20), ("1", 30), ("A", 40)]),
            page(2, [("LISTENING | ANSWER KEY", 10),
                     ("Part 1", 20), ("1", 30), ("B", 40)]),
            page(3, [("WRITING | SAMPLE SCRIPTS WITH EXAMINER COMMENTS", 10),
                     ("Question 1", 20), ("Part 1", 30), ("1", 40), ("C", 50)]),
        ]
        reading = cp.parse_answer_keys(pages, section="reading")
        listening = cp.parse_answer_keys(pages, section="listening")
        self.assertEqual(reading[1][1], "A")
        self.assertEqual(listening[1][1], "B")

    def test_answer_variants_and_signature(self):
        self.assertEqual(cp.answer_signature("a / this"),
                         cp.answer_signature("this/a"))
        self.assertEqual(cp.answer_signature("which/that"),
                         cp.answer_signature("that / which"))
        cow = cp.answer_signature("(a) cow")
        self.assertIn("cow", cow)
        self.assertIn("a cow", cp.answer_variants("(a) cow"))
        self.assertIn("cow", cp.answer_variants("(a) cow"))
        self.assertIn("the stars", cp.answer_variants("(the) stars"))
        self.assertIn("stars", cp.answer_signature("(the) stars"))
        # examiner notes are discarded
        notes = cp.answer_signature(
            "(the) (dark) gardens | (with (lurking) cats)")
        self.assertIn("gardens", notes)
        self.assertEqual([v.lower() for v in cp.answer_variants("large (not big)")],
                         ["large"])
        # OR joins alternatives (FCE Part 4)
        ors = cp.answer_signature("even though | it is/ was/had been OR "
                                  "even after/when it started/had started")
        self.assertIn("eventhough", ors)
        self.assertIn("itis", ors)
        self.assertIn("evenafter", ors)
        # misspellings listed as acceptable remain variants
        self.assertIn("suger", cp.answer_signature("sugar | suger"))

    def test_transcript_end_pages_words_and_digits(self):
        pages = [
            page(1, [("That is the end of Part One.", 10),
                     ("That is the end of part 2.", 20)]),
            page(2, [("That is the end of Part 3.", 10)]),
        ]
        self.assertEqual(cp.parse_transcript_end_pages(pages),
                         {1: 1, 2: 1, 3: 2})


class AudioMappingTests(unittest.TestCase):
    def test_single_file_shared_by_all_parts(self):
        files = ["ket-audio.mp3"]
        for part in range(1, 6):
            self.assertEqual(cp.audio_files_for_part(files, 5, part),
                             files)

    def test_one_file_per_part(self):
        files = [f"fce3-audio0{i}.mp3" for i in range(4)]
        self.assertEqual(cp.audio_files_for_part(files, 4, 2),
                         ["fce3-audio01.mp3"])

    def test_fce_eight_plus_three_layout(self):
        files = sorted([f"fce-{i:02d}.mp3" for i in range(11)])
        self.assertEqual(cp.audio_files_for_part(files, 4, 1),
                         files[:8])
        self.assertEqual(cp.audio_files_for_part(files, 4, 2), ["fce-08.mp3"])
        self.assertEqual(cp.audio_files_for_part(files, 4, 4), ["fce-10.mp3"])
        plan = cp.audio_plan(files, 4, 1, list(range(1, 9)))
        self.assertEqual(plan[0], {"number": 1, "file": "fce-00.mp3"})
        self.assertEqual(len(plan), 8)


class OcrBackendTests(unittest.TestCase):
    def test_result_to_page_layout_scales_pixel_boxes(self):
        result = {
            "width": 1400, "height": 1980,
            "parsing_res_list": [
                {"block_label": "text", "block_content": "Part 1",
                 "block_bbox": [100, 200, 400, 260]},
                {"block_label": "number", "block_content": "2",
                 "block_bbox": [680, 60, 720, 100]},
            ],
        }
        layout = ocr_backend.result_to_page_layout(
            result, page_no=2, page_width_pt=595.0, page_height_pt=842.0)
        self.assertEqual(layout["source"], "paddleocr-vl")
        by_text = {b["text"]: b["bbox"] for b in layout["blocks"]}
        # 595/1400 = 0.425 ; 842/1980 = 0.42525...
        self.assertAlmostEqual(by_text["Part 1"][0], 42.5, places=1)
        self.assertAlmostEqual(by_text["Part 1"][1], 85.05, places=1)
        self.assertIn("Part 1", layout["text"])

    def test_result_without_size_is_rejected(self):
        with self.assertRaises(ocr_backend.OcrError):
            ocr_backend.result_to_page_layout({}, page_no=1,
                                              page_width_pt=595,
                                              page_height_pt=842)

    def test_third_party_metadata_and_missing_weights(self):
        meta = ocr_backend.THIRD_PARTY
        self.assertEqual(meta["papercutter_vl"]["license"], "MIT")
        self.assertEqual(meta["paddleocr"]["license"], "Apache-2.0")
        self.assertEqual(meta["paddleocr"]["pipeline_version"], "v1")
        engine = ocr_backend.PaddleOCRVLEngine(model_root="Z:/no/such/dir")
        self.assertFalse(engine.available())
        with self.assertRaises(ocr_backend.OcrError):
            engine._load()


if __name__ == "__main__":
    unittest.main()
