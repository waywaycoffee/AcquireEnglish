import copy
import unittest

from tools.question_bank import audit, spec, validate


def ket_index():
    return copy.deepcopy(audit.candidate_index("ket"))


class ValidateCandidateTest(unittest.TestCase):
    def test_pet7_source_offsets(self):
        from tools.cambridge import papers
        reading, writing, listening, speaking = papers.definition("pet7")[2]
        self.assertEqual(list(papers.pages(reading[0][0])), [2, 3])
        self.assertIn("talent show", writing[0][2][0])
        self.assertEqual(papers.transcript_start("pet7", "pet"), 2)
        self.assertEqual(listening[2][2][2], "hall/school hall")
        self.assertEqual([p[0] for p in speaking], [[19,20], [21], [22], [22]])

    def test_frozen_scope_excludes_new_candidates(self):
        data = copy.deepcopy(audit.candidate_index("pet"))
        data["sets"] = data["sets"][:6]
        result = validate.validate_index("pet", data, mode="candidate", expect_sets=6)
        self.assertTrue(result.passed, result.errors)
        self.assertEqual(result.objective_questions, 342)
        self.assertFalse(validate.validate_index("pet", data, mode="candidate",
                                                expect_sets=7).passed)

    def test_candidate_is_clean(self):
        result = validate.validate_index("ket", ket_index(), mode="candidate")
        self.assertTrue(result.passed, [i.line() for i in result.errors])
        self.assertEqual(result.parts_ok, 14)
        self.assertEqual(result.objective_questions, 6 * 55)

    def test_every_level_is_clean(self):
        for level_id in ("ket", "pet", "fce"):
            data = audit.candidate_index(level_id)
            result = validate.validate_index(level_id, data, mode="candidate")
            self.assertTrue(result.passed,
                            (level_id, [i.line() for i in result.errors]))
            self.assertEqual(result.parts_ok,
                             len(result.parts))

    def test_letter_count_mismatch(self):
        data = ket_index()
        data["sets"][0]["papers"][0]["sections"][0]["keys"] = ["B", "C"]
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertFalse(result.passed)
        self.assertFalse(result.parts[(1, 1)])
        self.assertIn("expected 6", result.errors[0].message)

    def test_choice_letter_out_of_range(self):
        data = ket_index()
        data["sets"][0]["papers"][0]["sections"][0]["keys"][0] = "D"
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any("not one of ABC" in i.message
                            for i in result.errors))

    def test_writing_part_needs_writing_mode(self):
        data = ket_index()
        data["sets"][0]["papers"][0]["sections"][5]["mode"] = 0
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any("expected -1" in i.message for i in result.errors))

    def test_missing_pages(self):
        data = ket_index()
        data["sets"][0]["papers"][0]["sections"][2]["pages"] = []
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any(i.code == "pages" for i in result.errors))

    def test_audio_only_on_listening(self):
        data = ket_index()
        data["sets"][0]["papers"][0]["audio"] = ["x.mp3"]
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any("non-listening paper carries audio" in i.message
                            for i in result.errors))

    def test_published_audio_required(self):
        data = ket_index()
        data["sets"][0]["papers"][1]["audio"] = []
        result = validate.validate_index("ket", data, mode="published")
        self.assertTrue(any("without audio" in i.message
                            for i in result.errors))

    def test_duplicate_set_name(self):
        data = ket_index()
        data["sets"][1]["name"] = data["sets"][0]["name"]
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any(i.code == "name" for i in result.errors))

    def test_wrong_level_header(self):
        data = ket_index()
        data["level"] = "pet"
        result = validate.validate_index("ket", data, mode="candidate")
        self.assertTrue(any(i.code == "level" for i in result.errors))

    def test_set_count_expectation(self):
        data = ket_index()
        result = validate.validate_index("ket", data, mode="candidate",
                                         expect_sets=1)
        self.assertFalse(result.passed)


class ValidatePublishedTest(unittest.TestCase):
    def published(self, level_id="fce"):
        data = audit.candidate_index(level_id)
        level_spec = spec.level(level_id)
        page_hash = "a" * 64
        track = 0
        for entry in data["sets"]:
            for paper_spec, paper in zip(level_spec.papers, entry["papers"]):
                if paper_spec.has_audio:
                    track += 1
                    paper["audio"] = [f"{track:064x}.mp3"]
                for section in paper["sections"]:
                    section["pages"] = [f"{page_hash}.jpg"
                                        for _ in section["pages"]]
        return data

    def test_hashed_media_accepted(self):
        data = self.published()
        result = validate.validate_index("fce", data, mode="published")
        self.assertTrue(result.passed, [i.line() for i in result.errors])

    def test_bad_hash_rejected(self):
        data = self.published()
        data["sets"][0]["papers"][0]["sections"][0]["pages"][0] = "not-a-hash.jpg"
        result = validate.validate_index("fce", data, mode="published")
        self.assertTrue(any("bad page reference" in i.message
                            for i in result.errors))

    def test_duplicate_page_warns(self):
        data = self.published()
        page = data["sets"][0]["papers"][0]["sections"][0]["pages"][0]
        data["sets"][1]["papers"][0]["sections"][0]["pages"][0] = page
        result = validate.validate_index("fce", data, mode="published")
        self.assertTrue(any(i.code == "duplicate-media" for i in result.warnings))


if __name__ == "__main__":
    unittest.main()
