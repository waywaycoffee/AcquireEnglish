import unittest
from prepare import prepare

TURN = dict(lesson="a"*16, move="expand", context="pets", child="Cat.",
            teacher="A cat! What color is it?", rights="synthetic", reviewed=True)


class Cases(unittest.TestCase):
    def test_lesson_holdout_and_duplicates(self):
        rows = [TURN, TURN, dict(TURN, child="A dog."), dict(TURN, lesson="b"*16, child="A rabbit.")]
        splits, counts = prepare(rows)
        self.assertEqual(counts["expand"], 3)
        self.assertEqual(sorted(map(len, splits.values())), [1, 2])
        for split in splits.values():
            text = str(split)
            self.assertEqual("A dog." in text, "Cat." in text)
            self.assertNotIn(TURN["lesson"], text)

    def test_reject(self):
        for edit in (dict(move="finish"),dict(reviewed=False),dict(rights="unknown"),
                     dict(child="My name is Ada"), dict(teacher="Yes? Really?"),
                     dict(teacher="Different."),dict(email="test")):
            with self.subTest(edit=edit), self.assertRaisesRegex(ValueError, "row 2"):
                prepare([TURN, dict(TURN, **edit)])
