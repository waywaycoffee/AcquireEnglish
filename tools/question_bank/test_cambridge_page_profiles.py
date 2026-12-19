from __future__ import annotations

import unittest

from cambridge_page_profiles import expected_prefix_for, validate_page_set

JPG = "a" * 64 + ".jpg"
MP3 = "b" * 64 + ".mp3"


def _keys(count: int, mode: int) -> list[str]:
    if mode < 0:
        return ["task prompt"] * count
    if mode == 0:
        return ["answer"] * count
    alphabet = "ABCDEFGH"
    return [alphabet[i % mode] for i in range(count)]


def _set(level: str = "fce") -> dict:
    from cambridge_page_profiles import FCE_PROFILE, PET_PROFILE

    profile = FCE_PROFILE if level == "fce" else PET_PROFILE
    papers = []
    for paper_index, paper_profile in enumerate(profile):
        sections = []
        for count, mode_spec in zip(paper_profile.key_counts, paper_profile.modes):
            mode = mode_spec[-1] if isinstance(mode_spec, tuple) else mode_spec
            sections.append({"pages": [JPG], "mode": mode, "keys": _keys(count, mode)})
        audio = [f"{i:064x}.mp3" for i in range(4)] if paper_index == 2 else []
        script = [JPG] if level == "pet" and paper_index == 2 else []
        papers.append({
            "minutes": paper_profile.minutes,
            "audio": audio,
            "script": script,
            "sections": sections,
        })
    return {"id": "fce5" if level == "fce" else "pet10", "name": "test", "papers": papers}


class CambridgePageProfileTests(unittest.TestCase):
    def test_valid_fce_profile_allows_empty_script_and_five_way_matching(self):
        data = _set("fce")
        validate_page_set(data, "fce")
        self.assertEqual(data["papers"][2]["script"], [])
        self.assertEqual(data["papers"][0]["sections"][6]["mode"], 5)

    def test_fce_part7_may_have_four_or_five_options(self):
        for mode in (4, 5):
            with self.subTest(mode=mode):
                data = _set("fce")
                p7 = data["papers"][0]["sections"][6]
                p7["mode"] = mode
                p7["keys"] = ["A"] * 10
                validate_page_set(data, "fce")

    def test_fce_rejects_wrong_key_count(self):
        data = _set("fce")
        data["papers"][2]["sections"][1]["keys"].pop()
        with self.assertRaisesRegex(ValueError, "expected 10 keys"):
            validate_page_set(data, "fce")

    def test_fce_rejects_letter_outside_mode_width(self):
        data = _set("fce")
        data["papers"][2]["sections"][2]["keys"] = ["I", "B", "C", "D", "E"]
        with self.assertRaisesRegex(ValueError, "invalid choice 'I'"):
            validate_page_set(data, "fce")

    def test_fce_requires_four_unique_audio_tracks(self):
        data = _set("fce")
        data["papers"][2]["audio"][-1] = data["papers"][2]["audio"][0]
        with self.assertRaisesRegex(ValueError, "four unique audio"):
            validate_page_set(data, "fce")

    def test_fce_rejects_audio_on_reading_paper(self):
        data = _set("fce")
        data["papers"][0]["audio"] = [MP3]
        with self.assertRaisesRegex(ValueError, "only listening"):
            validate_page_set(data, "fce")

    def test_pet_profile_remains_six_reading_parts_and_script_pages(self):
        data = _set("pet")
        validate_page_set(data, "pet")
        self.assertEqual([len(p["sections"]) for p in data["papers"]], [6, 2, 4, 4])
        self.assertEqual(
            [len(s["keys"]) for s in data["papers"][0]["sections"]],
            [5, 5, 5, 5, 6, 6],
        )
        data["papers"][2]["script"] = []
        with self.assertRaisesRegex(ValueError, "transcript pages"):
            validate_page_set(data, "pet")

    def test_expected_prefixes_keep_existing_index_history(self):
        self.assertEqual(expected_prefix_for("fce"), ("fce", "fce2", "fce3", "fce4"))
        self.assertEqual(
            expected_prefix_for("pet"),
            tuple(f"pet{i}" if i > 1 else "pet" for i in range(1, 10)),
        )


if __name__ == "__main__":
    unittest.main()
