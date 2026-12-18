import sqlite3
import tempfile
import unittest
from pathlib import Path
import zipfile

from tools.question_bank import library_import as lib


class LibraryTests(unittest.TestCase):
    def test_resume_and_changed_size(self):
        db = sqlite3.connect(":memory:")
        rows = [("KET/book.pdf", 20), ("PET/audio.mp3", 100), ("FCE/setup.exe", 10)]
        lib.initialize(db, rows)
        db.execute("UPDATE sources SET status='stored' WHERE ext='.pdf'")
        lib.initialize(db, rows)
        self.assertEqual(dict(db.execute("SELECT ext,status FROM sources")),
                         {".pdf": "stored", ".mp3": "queued", ".exe": "excluded"})
        lib.initialize(db, [("KET/book.pdf", 22)])
        self.assertEqual(db.execute("SELECT status FROM sources WHERE ext='.pdf'").fetchone(),
                         ("queued",))
        with self.assertRaises(ValueError):
            lib.initialize(db, [("KET/../outside", 1)])
        db.close()

    def test_archives_are_indexed_without_extracting_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp)/"a.zip"
            with zipfile.ZipFile(f, "w") as z:
                z.writestr("../x", "do not execute")
            info = lib.inspect_file(f, ".zip")
            self.assertTrue(info["needs_review"])
            self.assertEqual(info["members"][0]["path"], "../x")
            self.assertEqual(list(Path(tmp).iterdir()), [f])

    def test_presentation_text(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp)/"test.pptx"
            with zipfile.ZipFile(f, "w") as z:
                z.writestr("ppt/slides/slide1.xml", "<slide><t>Choice</t></slide>")
            self.assertEqual(lib.inspect_file(f, ".pptx")["members"][0]["text"], "Choice")
