import unittest

from crosscheck_ket_answer_ocr import (
    answer_variants,
    listening_answer_block,
    norm,
    run_crosscheck,
)


class KetAnswerOcrCrosscheckTest(unittest.TestCase):
    def test_fullwidth_digits_and_letters_normalize(self):
        self.assertEqual(norm("９Ａ"), "9A")
        self.assertEqual(norm("24(th) July"), "24THJULY")

    def test_optional_answer_variants_include_both_forms(self):
        self.assertEqual(
            answer_variants("but / (al)though / however"),
            ["BUT", "ALTHOUGH", "THOUGH", "HOWEVER"],
        )

    def test_listening_cut_ignores_running_title_transcript(self):
        text = (
            "Test 1 answer key and transcript\n"
            "Listening\n1C\n2A\n"
            "Transcript\n"
            "The recording begins here.\n"
        )
        block = listening_answer_block(text)
        self.assertIn("1C", block)
        self.assertNotIn("recording begins", block)

    def test_global_listening_question_numbers_continue_across_parts(self):
        answer_visual = {
            "tests": [
                {
                    "test": 1,
                    "reading_answer_page_index": 0,
                    "listening_answer_and_transcript_start_index": 1,
                    "reading_use_of_english": [
                        {"part": 1, "mode": 1, "answers": ["C"]}
                    ],
                    "listening": [
                        {"part": 1, "mode": 1, "answers": ["C"]},
                        {"part": 2, "mode": 0, "answers": ["blue"]},
                    ],
                }
            ]
        }
        ocr_pages = {
            0: {"text": "Reading\n1C"},
            1: {"text": "Listening\n1C\n6 blue\nTranscript\nspoken text"},
        }

        class FakePath:
            def __init__(self, page_dir: str):
                self.page_dir = page_dir

            def __truediv__(self, name: str):
                page = int(name[1:5])
                return FakeFile(ocr_pages[page])

        class FakeFile:
            def __init__(self, data: dict):
                self.data = data

            def read_text(self, encoding: str):
                import json

                return json.dumps(self.data, ensure_ascii=False)

        report = run_crosscheck(answer_visual, FakePath("unused"))
        self.assertEqual(report["summary"], {"match": 3, "review": 0})


if __name__ == "__main__":
    unittest.main()
