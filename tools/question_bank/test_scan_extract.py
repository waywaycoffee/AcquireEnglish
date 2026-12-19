import unittest

from tools.question_bank import cambridge_parse as cp
from tools.question_bank import scan_extract


def _page(number, width=500, height=600, lines=()):
    out = []
    for i, (x0, y0, x1, y1, text) in enumerate(lines):
        out.append(cp.Line(number, (x0, y0, x1, y1), text,
                           ((text, x0, y0, x1, y1),)))
    return cp.PageLayout(number, width, height, "\n".join(t for *_, t in lines),
                         [], out, source="ocr-cache", has_content=bool(out))


class ScanExtractTests(unittest.TestCase):
    def test_page_offsets_mirror_papers_build(self):
        pages = [None] * 20
        # KET5 reading PDF page 1 is separate; reading slice starts at page 2.
        ket5 = scan_extract.RoleView(pages[:11], list(range(2, 12)), 2,
                                     "ket5-reading.pdf")
        self.assertEqual(
            scan_extract.part_local_pages("ket5", "ket", "reading", "4", ket5),
            [3])
        # PET combined booklet: reading local = PDF page; writing +9, listening +11.
        pet = scan_extract.RoleView(pages, list(range(1, 21)), 1,
                                    "pet3-reading.pdf")
        self.assertEqual(
            scan_extract.part_local_pages("pet3", "pet", "reading", "23", pet),
            [1, 2])
        self.assertEqual(
            scan_extract.part_local_pages("pet3", "pet", "writing", "2", pet),
            [11])
        self.assertEqual(
            scan_extract.part_local_pages("pet3", "pet", "listening", "23", pet),
            [13, 14])
        self.assertEqual(
            scan_extract.part_local_pages("pet3", "pet", "speaking", [19], pet),
            [19])

    def test_expected_number_table_is_cumulative_across_parts(self):
        specs = [("1", 3, "ABC"), ("2", 0, ["x", "y"]),
                 ("9", -1, ["Write..."])]
        self.assertEqual(scan_extract.expected_number_table(specs),
                         [[1, 2, 3], [4, 5], []])

    def test_anchor_matches_ocr_leading_one_as_four_and_skips_footer(self):
        self.assertTrue(scan_extract._anchor_token_matches(14, "44"))
        self.assertFalse(scan_extract._anchor_token_matches(15, "44"))
        page = _page(1, height=600, lines=[
            (20, 90, 260, 102, "44 What do we learn about bath bombs?"),
            (300, 570, 330, 582, "44"),
        ])
        items, found, recovered = scan_extract._anchor_lines(
            [page], [1], [14])
        self.assertEqual(found[14], 0)
        self.assertEqual(recovered, {})

    def test_anchor_skips_time_like_notice_code(self):
        page = _page(1, height=600, lines=[
            (20, 90, 260, 102, "2 08:21"),
            (20, 300, 260, 312, "2 What time is the party?"),
        ])
        items, found, recovered = scan_extract._anchor_lines(
            [page], [1], [2])
        self.assertEqual(found[2], 1)
        self.assertEqual(recovered, {})

    def test_anchor_matches_ocr_six_as_eight(self):
        page = _page(1, height=720, lines=[
            (30, 608, 35, 625, "8"),
            (250, 608, 502, 625, "A The adventure park will be free for everyone to"),
        ])
        items, found, recovered = scan_extract._anchor_lines(
            [page], [1], [6])
        self.assertEqual(found[6], 0)
        self.assertEqual(recovered, {})

    def test_inline_options_physical_page_and_key_variants(self):
        page = _page(1, lines=[
            (20, 50, 80, 62, "Part 1"),
            (20, 90, 220, 102, "1 What colour is the bus?"),
            (40, 110, 240, 122, "A red"),
            (40, 130, 240, 142, "B blue"),
            (40, 150, 240, 162, "C green"),
        ])
        view = scan_extract.RoleView([page], [7], 7, "ket3-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="ABC", numbers=[1], listening=False,
            audio_files=[], audio_meta={}, part_count=1)
        q = payload["questions"][0]
        self.assertEqual(q["page"], 7)
        self.assertEqual(q["stem"], "What colour is the bus?")
        self.assertEqual(q["options"],
                         {"A": "red", "B": "blue", "C": "green"})
        self.assertEqual(q["options_kind"], "text")
        self.assertEqual(q["answer_raw"], "A")
        self.assertEqual(q["answer_variants"], ["A"])
        self.assertEqual(flags, [])

    def test_missing_option_flagged_and_not_marked_verified(self):
        page = _page(1, lines=[
            (20, 90, 220, 102, "1 What colour is the bus?"),
            (40, 110, 240, 122, "A red"),
        ])
        view = scan_extract.RoleView([page], [3], 3, "ket3-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="ABC", numbers=[1], listening=False,
            audio_files=[], audio_meta={}, part_count=1)
        q = payload["questions"][0]
        self.assertIn("见第3页", q["options"]["B"])
        self.assertIn("见第3页", q["options"]["C"])
        self.assertEqual(q["options_kind"], "image_reference")
        self.assertTrue(any(f["type"] == "ocr_options_incomplete" for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_reference" for f in flags))

    def test_option_cell_cleans_gutter_bars_page_footer_and_position_marker(self):
        cleaned = scan_extract._clean_option_cell(
            "A (4) afraid | haven't decided >/9 p.84) 9 e")
        self.assertEqual(cleaned, "afraid haven't decided")
        self.assertTrue(scan_extract._valid_option_cell(cleaned, ["A", "B", "C"]))

    def test_two_by_two_grid_recovers_missing_labels(self):
        lines = [
            (20, 450, 236, 460, "15 What would Rosie’s teacher say about her?"),
            (42, 467, 46, 476, "|"), (253, 467, 259, 476, "|"),
            (42, 533, 46, 542, "|"), (253, 533, 259, 542, "|"),
            (74, 489, 213, 499, "She already knew some things about growing fruit"),
            (74, 502, 225, 512, "was happy to share her knowledge."),
            (283, 489, 432, 499, "She was keen to find out how to do"),
            (284, 502, 395, 512, "things in the garden and joined in well."),
            (74, 554, 231, 564, "She suggested things that the class could do"),
            (74, 568, 196, 578, "vegetables they had grown."),
            (283, 554, 441, 564, "She enjoyed working in the garden a lot,"),
            (284, 568, 361, 578, "but she decided not to carry on with it."),
        ]
        page = _page(1, width=500, height=680, lines=lines)
        bank = scan_extract._grid_two_by_two_fallback(
            [page], [1], [11, 12, 13, 14, 15])
        self.assertIn(15, bank)
        options = bank[15]["options"]
        self.assertIn("already knew", options["A"])
        self.assertIn("keen to find out", options["B"])
        self.assertIn("suggested things", options["C"])
        self.assertIn("enjoyed working", options["D"])

    def test_two_by_two_grid_splits_merged_combined_label(self):
        lines = [
            (20, 450, 236, 460, "15 What would the writer say about her band?"),
            (38, 467, 466, 475, "AB"),
            (38, 533, 45, 541, "C"), (248, 532, 255, 540, "D"),
            (74, 489, 213, 499, "She enjoyed making music with"),
            (74, 502, 225, 512, "other people in the band."),
            (283, 489, 432, 499, "She wanted to practise music more"),
            (284, 502, 395, 512, "after the concert had finished."),
            (74, 554, 231, 564, "She doubted whether she would"),
            (74, 568, 196, 578, "continue singing in public."),
            (283, 554, 441, 564, "She was proud of how the band"),
            (284, 568, 361, 578, "had performed together."),
        ]
        page = _page(1, width=500, height=680, lines=lines)
        bank = scan_extract._grid_two_by_two_fallback(
            [page], [1], [11, 12, 13, 14, 15])
        self.assertIn(15, bank)
        options = bank[15]["options"]
        self.assertIn("making music", options["A"])
        self.assertIn("practise music", options["B"])
        self.assertIn("continue singing", options["C"])
        self.assertIn("proud of", options["D"])

    def test_two_column_notice_and_choices_are_split_by_coordinates(self):
        page = _page(1, width=595, height=842, lines=[
            (78, 170, 121, 181, "PART 1"),
            (78, 264, 82, 276, "1"),
            (272, 264, 435, 276, "The club wants to find people who"),
            (140, 294, 189, 306, "Bored with computer games?"),
            (272, 294, 435, 306, "A like playing a variety of games."),
            (128, 325, 202, 344, "Looking for a different hobby?"),
            (272, 325, 475, 344, "B are interested in trying something new."),
            (114, 353, 214, 367, "Join us at chess club!"),
            (272, 353, 503, 367, "C have experience of computer chess."),
        ])
        view = scan_extract.RoleView([page], [1], 1, "ket3-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="A", numbers=[1], listening=False,
            audio_files=[], audio_meta={}, part_count=1)
        q = payload["questions"][0]
        self.assertIn("Join us at chess club!", q["stem"])
        self.assertIn("The club wants to find people who", q["stem"])
        self.assertNotIn("A like playing", q["stem"])
        self.assertEqual(q["options"], {
            "A": "like playing a variety of games.",
            "B": "are interested in trying something new.",
            "C": "have experience of computer chess.",
        })
        self.assertEqual(q["options_kind"], "text")
        self.assertTrue(any(f["type"] == "ocr_two_column_recovered" for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_two_column_ignores_stray_lowercase_letter_and_apostrophe_label(self):
        page = _page(1, width=595, height=842, lines=[
            (78, 170, 121, 181, "PART 1"),
            (74, 236, 90, 251, "a"),
            (78, 264, 82, 276, "1"),
            (140, 294, 189, 306, "Are you sure about the trainers?"),
            (272, 294, 435, 306, "A’ aphotograph."),
            (128, 325, 202, 344, "Looking for a hobby?"),
            (272, 325, 475, 344, "B an exhibition."),
            (114, 353, 214, 367, "Join us online!"),
            (272, 353, 503, 367, "C acompetition."),
        ])
        view = scan_extract.RoleView([page], [1], 1, "ket6-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="ABC", numbers=[1], listening=False,
            audio_files=[], audio_meta={}, part_count=1)
        q = payload["questions"][0]
        self.assertIn("Are you sure", q["stem"])
        self.assertNotIn("photograph", q["stem"])
        self.assertEqual(q["options"], {
            "A": "aphotograph.",
            "B": "an exhibition.",
            "C": "acompetition.",
        })
        self.assertTrue(any(f["type"] == "ocr_two_column_recovered" for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_two_column_drops_footer_reference_and_stray_letter(self):
        page = _page(1, width=595, height=842, lines=[
            (30, 90, 35, 107, "1"),
            (40, 90, 200, 107, "What does the notice say?"),
            (250, 90, 502, 107, "A The adventure park will be free for everyone to"),
            (271, 110, 347, 127, "visit next week."),
            (250, 140, 502, 168, "B If you pay now and return this week, you won't"),
            (250, 146, 364, 202, "C pay asecond time."),
            (271, 180, 495, 200, "People who have already visited can pay less"),
            (271, 200, 318, 218, "nex t time."),
            (299, 190, 300, 200, "F"),
            (399, 230, 468, 247, "=>/@ p.111"),
            (497, 230, 510, 247, "57"),
        ])
        view = scan_extract.RoleView([page], [1], 1, "ket6-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="ABC", numbers=[1], listening=False,
            audio_files=[], audio_meta={}, part_count=1)
        q = payload["questions"][0]
        self.assertEqual(q["options"]["A"],
                         "The adventure park will be free for everyone to visit next week.")
        self.assertEqual(q["options"]["B"],
                         "If you pay now and return this week, you won't")
        self.assertEqual(q["options"]["C"],
                         "pay asecond time. People who have already visited can pay less nex t time.")
        self.assertTrue(any(f["type"] == "ocr_two_column_recovered" for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_bare_label_columns_map_to_shared_option_headers(self):
        page = _page(1, width=595, height=842, lines=[
            (84, 67, 130, 78, "PART 2"),
            (373, 172, 401, 196, "Frank"),
            (441, 172, 467, 196, "Marc"),
            (517, 172, 541, 196, "Ivan"),
            (92, 210, 336, 240, "7 Who says he’s pleased about how quickly he improved?"),
            (383, 210, 390, 223, "A"),
            (449, 210, 457, 223, "B"),
            (524, 210, 533, 223, "c"),
            (92, 267, 333, 280, "9 Who needs to know a foreign language?"),
            (383, 267, 390, 280, "A"),
            (449, 267, 457, 280, "B"),
            (524, 267, 533, 280, "c"),
        ])
        view = scan_extract.RoleView([page], [3], 3, "ket3-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=2, mode=3,
            expected=["A", "A"], numbers=[7, 9], listening=False,
            audio_files=[], audio_meta={}, part_count=5)
        for q in payload["questions"]:
            self.assertEqual(q["options"], {"A": "Frank", "B": "Marc", "C": "Ivan"})
            self.assertEqual(q["options_kind"], "shared_material")
            self.assertNotIn("A B C", q["stem"])
        self.assertTrue(any(
            f["type"] == "ocr_shared_option_bank_recovered" for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_shared_matching_bank_recovers_ket_listening_part5(self):
        lines = [
            (44, 53, 94, 90, "PART 5"),
            (45, 118, 279, 136, "For each question, choose the correct answer."),
            (45, 166, 494, 178, "Which team is each person in?"),
        ]
        people = [
            (347, "21", "Sofia"), (409, "22", "Aidan"),
            (471, "23", "Tina"), (533, "24", "Nick"),
            (595, "25", "Katrina"),
        ]
        brackets = ["[]", "[]", "FS]", "[]", "[ |"]
        sports = [
            (347, "A", "baseball"), (395, "B", "basketball"),
            (436, "Cc", "cycling"), (471, "D", "football"),
            (520, "E", "hockey"), (561, "F", "swimming"),
            (595, "G", "tennis"), (643, "H", "volleyball"),
        ]
        for (y, number, name), bracket in zip(people, brackets):
            lines.extend([
                (45, y, 60, y + 25, number),
                (92, y, 127, y + 25, name),
                (188, y, 214, y + 25, bracket),
            ])
        for y, label, sport in sports:
            lines.extend([
                (345, y, 352, y + 12, label),
                (385, y, 435, y + 12, sport),
            ])
        lines.append((368, 762, 494, 782, ">| p.96||G"))
        page = _page(1, width=595, height=842, lines=lines)
        view = scan_extract.RoleView([page], [6], 6, "ket4-listening.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=5, mode=8,
            expected="ABCDE", numbers=[21, 22, 23, 24, 25], listening=True,
            audio_files=[], audio_meta={}, part_count=5)
        expected_options = {
            "A": "baseball", "B": "basketball", "C": "cycling",
            "D": "football", "E": "hockey", "F": "swimming",
            "G": "tennis", "H": "volleyball",
        }
        self.assertEqual([q["q_no"] if "q_no" in q else q["number"]
                          for q in payload["questions"]], [21, 22, 23, 24, 25])
        for q in payload["questions"]:
            self.assertEqual(q["options"], expected_options)
            self.assertEqual(q["options_kind"], "shared_material")
            self.assertNotIn("[OCR选项", q["stem"])
        self.assertEqual(payload["questions"][0]["stem"], "Sofia")
        self.assertEqual(payload["questions"][1]["stem"], "Aidan")
        self.assertEqual(payload["questions"][2]["stem"], "Tina")
        self.assertEqual(payload["questions"][4]["stem"], "Katrina")
        self.assertEqual(payload["questions"][0]["options"]["H"], "volleyball")
        self.assertTrue(all(
            any(f["type"] == "ocr_shared_matching_bank_recovered"
                and f["q_no"] == q for f in flags)
            for q in (21, 22, 23, 24, 25)))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_matching_short_person_name_is_not_flagged_and_underscore_cleaned(self):
        lines = [
            (44, 53, 94, 90, "PART 5"),
            (45, 118, 279, 136, "Which activity does each person choose?"),
            (45, 166, 127, 191, "21"),
            (92, 166, 127, 191, "Amy"),
        ]
        sports = [
            (347, "A", "swimming"), (395, "B", "cycling"),
            (436, "C", "running"), (471, "D", "football"),
            (520, "E", "hockey"), (561, "F", "tennis"),
            (595, "G", "_ teacher"), (643, "H", "volleyball"),
        ]
        for y, label, text in sports:
            lines.extend([(345, y, 352, y + 12, label),
                          (385, y, 435, y + 12, text)])
        page = _page(1, width=595, height=842, lines=lines)
        loc = {21: cp.QuestionLocation(21, 1, (45, 166, 127, 191))}
        bank = scan_extract._matching_bank_fallback([page], [1], [21], loc, 8)
        self.assertEqual(bank[21]["options"]["G"], "teacher")
        view = scan_extract.RoleView([page], [6], 6, "ket5-listening.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=5, mode=8,
            expected="G", numbers=[21], listening=True,
            audio_files=[], audio_meta={}, part_count=5)
        q = payload["questions"][0]
        self.assertEqual(q["stem"], "Amy")
        self.assertFalse(any(f["type"] == "ocr_stem_suspect" for f in flags))

    def test_two_column_matching_bank_keeps_columns_separate(self):
        lines = [
            (24, 80, 42, 92, "A"), (42, 80, 68, 92, "Land"),
            (68, 80, 96, 92, "facts"),
            (240, 80, 258, 92, "B"), (262, 80, 318, 92, "Whizzkids"),
            (42, 96, 126, 108, "This site has great articles"),
            (258, 96, 330, 108, "This site explains hidden"),
            (24, 220, 42, 232, "C"), (42, 220, 96, 232, "Look here!"),
            (240, 220, 258, 232, "D"), (258, 220, 300, 232, "Spaces"),
            (24, 340, 42, 352, "E"), (42, 340, 96, 352, "Global"),
            (240, 340, 258, 352, "F"), (258, 340, 318, 352, "Landscapes"),
            (24, 510, 42, 522, "G"), (42, 510, 96, 522, "Geokids"),
            (240, 510, 258, 522, "H"), (258, 510, 300, 522, "Facts"),
        ]
        page = _page(1, width=500, height=680, lines=lines)
        numbers = [6, 7, 8, 9, 10]
        loc = {n: cp.QuestionLocation(n, 1, (24, 80, 120, 100)) for n in numbers}
        bank = scan_extract._matching_bank_fallback([page], [1], numbers, loc, 8)
        options = bank[6]["options"]
        self.assertIn("Land facts", options["A"])
        self.assertIn("This site has great articles", options["A"])
        self.assertNotIn("Whizzkids", options["A"])
        self.assertIn("Whizzkids", options["B"])
        self.assertIn("This site explains hidden", options["B"])
        self.assertNotIn("Land facts", options["B"])

    def test_cross_page_two_column_matching_bank_and_label_on_same_line(self):
        question_lines = [
            (45, 100, 120, 120, "6 Hikari wants a railway through landscapes"),
            (45, 180, 120, 200, "7 Millie wants a railway near the coast"),
            (45, 260, 120, 280, "8 Olaf wants children’s activities"),
            (45, 340, 120, 360, "9 Mario wants a history exhibition"),
            (45, 420, 120, 440, "10 Serge wants wildlife and a competition"),
        ]
        bank_lines = [
            (24, 80, 126, 92, "A Land facts"), (240, 80, 330, 92, "B Whizzkids"),
            (42, 96, 126, 108, "deserts around the world"),
            (258, 96, 330, 108, "a great article about animal bones"),
            (24, 220, 126, 232, "C Look here!"), (240, 220, 300, 232, "D Spaces"),
            (24, 360, 126, 372, "E Global"), (240, 360, 318, 372, "F Landscapes"),
            (24, 510, 126, 522, "G Viaduct Railway"),
            (240, 510, 300, 522, "H Delland Railway"),
            (42, 528, 126, 540, "scenery and station stalls"),
            (258, 528, 330, 540, "dolphins and light meals"),
        ]
        page1 = _page(1, width=500, height=680, lines=question_lines)
        page2 = _page(2, width=500, height=680, lines=bank_lines)
        numbers = [6, 7, 8, 9, 10]
        loc = {n: cp.QuestionLocation(n, 1, (45, 100 + (n - 6) * 80, 120, 120 + (n - 6) * 80))
               for n in numbers}
        bank = scan_extract._matching_bank_fallback([page1, page2], [1, 2], numbers, loc, 8)
        options = bank[6]["options"]
        self.assertIn("deserts around the world", options["A"])
        self.assertIn("a great article about animal bones", options["B"])
        self.assertIn("scenery and station stalls", options["G"])
        self.assertIn("dolphins and light meals", options["H"])
        self.assertEqual(options["G"], "Viaduct Railway scenery and station stalls")
        self.assertEqual(options["H"], "Delland Railway dolphins and light meals")

    def test_option_matrix_recovers_noisy_choice_labels(self):
        rows = [
            (381, "21 A styles", "B types", "C ranges", "D contents"),
            (413, "22 =A trouble", "B difficulty", "C test", "D challenge"),
            (444, "23) A mild", "B soft", "¢ light", "D fair"),
        ]
        xs = [36, 167, 270, 371]
        lines = [(36, 50, 70, 58, "Part 5")]
        for y, a, b, c, d in rows:
            lines.extend([
                (xs[0], y, 120, y + 10, a),
                (xs[1], y, 220, y + 10, b),
                (xs[2], y, 315, y + 10, c),
                (xs[3], y, 426, y + 10, d),
            ])
        page = _page(1, width=485, height=680, lines=lines)
        view = scan_extract.RoleView([page], [9], 9, "pet3-reading.pdf")
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=5, mode=4,
            expected="ABCD", numbers=[21, 22, 23], listening=False,
            audio_files=[], audio_meta={}, part_count=5)
        by_no = {q["number"]: q for q in payload["questions"]}
        self.assertEqual(by_no[22]["options"],
                         {"A": "trouble", "B": "difficulty", "C": "test", "D": "challenge"})
        self.assertEqual(by_no[23]["options"],
                         {"A": "mild", "B": "soft", "C": "light", "D": "fair"})
        self.assertTrue(any(
            f["type"] == "ocr_option_matrix_recovered" and f["q_no"] == 22
            for f in flags))
        self.assertFalse(any(f["type"] == "ocr_options_incomplete" for f in flags))

    def test_listening_audio_refs_mapped_and_answer_variants(self):
        page = _page(1, lines=[
            (20, 90, 220, 102, "1 Where is the park?"),
            (40, 110, 240, 122, "A next to the bank"),
            (40, 130, 240, 142, "B near the school"),
            (40, 150, 240, 162, "C behind the library"),
        ])
        view = scan_extract.RoleView([page], [1], 1, "ket3-listening.pdf")
        meta = {"ket3-a.mp3": {"sha256": "a" * 64, "duration_sec": 10.0}}
        payload, flags = scan_extract.build_scanned_part(
            view=view, span_local=[1], part_no=1, mode=3,
            expected="ABC", numbers=[1], listening=True,
            audio_files=["ket3-a.mp3"], audio_meta=meta, part_count=1)
        q = payload["questions"][0]
        self.assertEqual(q["audio_refs"][0]["sha256"], "a" * 64)
        self.assertEqual(q["answer_variants"], ["A"])


if __name__ == "__main__":
    unittest.main()