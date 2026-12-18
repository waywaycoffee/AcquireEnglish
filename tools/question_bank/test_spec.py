import unittest

from tools.question_bank import catalog_audit, spec


class SpecTest(unittest.TestCase):
    def test_part_totals(self):
        self.assertEqual(spec.KET.part_count, 14)
        self.assertEqual(spec.PET.part_count, 16)
        self.assertEqual(spec.FCE.part_count, 17)
        self.assertEqual(spec.TOTAL_PARTS, 47)

    def test_objective_totals(self):
        self.assertEqual(spec.KET.objective_questions, 55)
        self.assertEqual(spec.PET.objective_questions, 57)
        self.assertEqual(spec.FCE.objective_questions, 82)

    def test_paper_questions_match_parts(self):
        expected = {
            "ket": [32, 25, 0],
            "pet": [32, 2, 25, 0],
            "fce": [52, 2, 30, 0],
        }
        for level_id, counts in expected.items():
            level = spec.level(level_id)
            self.assertEqual([p.question_count for p in level.papers], counts)
            for paper in level.papers:
                self.assertEqual(
                    paper.question_count,
                    sum(part.questions for part in paper.parts))

    def test_speaking_parts_have_no_items(self):
        for level in spec.LEVELS.values():
            speaking = [part for paper in level.papers
                        for part in paper.parts
                        if part.focus == spec.SPEAKING]
            self.assertTrue(speaking)
            for part in speaking:
                self.assertEqual(part.questions, 0)
                self.assertEqual(part.mode, spec.MODE_SPEAKING)

    def test_set_codes_follow_publisher_naming(self):
        self.assertEqual(spec.KET.codes()[0], "ket")
        self.assertEqual(spec.KET.codes()[1], "ket2")
        self.assertEqual(spec.FCE.codes(), ["fce", "fce2", "fce3", "fce4"])

    def test_catalog_matches_transcription(self):
        problems = catalog_audit.differences()
        self.assertEqual(problems, [])

    def test_catalog_parser_sees_the_same_shape(self):
        catalog = catalog_audit.read_catalog()
        self.assertEqual(set(catalog), set(spec.LEVELS))
        for level_id, block in catalog.items():
            self.assertEqual(len(block["papers"]),
                             len(spec.level(level_id).papers))

    def test_missing_question_count_is_zero(self):
        catalog = catalog_audit.read_catalog()
        speaking = catalog["ket"]["papers"][2]
        self.assertEqual(speaking["question_count"], 0)


if __name__ == "__main__":
    unittest.main()
