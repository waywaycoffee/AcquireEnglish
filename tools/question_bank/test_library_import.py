import sqlite3
import tempfile
import unittest
from pathlib import Path
import zipfile
import hashlib
from unittest.mock import AsyncMock, patch

from tools.question_bank import library_import as lib
from tools.question_bank import library_search as search


class DownloadTests(unittest.IsolatedAsyncioTestCase):
    async def test_resume_without_prefix_duplication(self):
        import httpx
        data = b"A" * 65536 + b"B" * 150
        calls = []

        class Interrupted(httpx.AsyncByteStream):
            async def __aiter__(self):
                yield data[:65536]
                raise httpx.ReadError("interrupted")

        def response(req):
            calls.append(req.headers["range"])
            if len(calls) == 1:
                return httpx.Response(200, stream=Interrupted())
            return httpx.Response(206, content=data[65536:],
                                  headers={"Content-Range": "bytes 65536-65685/65686"})

        with tempfile.TemporaryDirectory() as tmp, patch("asyncio.sleep", new=AsyncMock()):
            client = AsyncMock()
            client.resolve_public_url.return_value = "https://example.test/file"
            f = Path(tmp)/"test"
            async with httpx.AsyncClient(transport=httpx.MockTransport(response)) as http:
                got = await lib.download(client, http, "book", len(data), f)
            self.assertEqual(got, hashlib.sha256(data).hexdigest())
            self.assertEqual(f.read_bytes(), data)
            self.assertEqual(calls, ["bytes=0-65685", "bytes=65536-65685"])


class LibraryTests(unittest.TestCase):
    def test_scans_release_cache_before_each_ocr_call(self):
        import pymupdf
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "scan.pdf"
            with pymupdf.open() as doc:
                for _ in range(2):
                    doc.new_page()
                doc.save(path)
            events = []
            with patch.object(pymupdf.TOOLS, "store_shrink",
                              side_effect=lambda n: events.append(n)), \
                    patch.object(lib.subprocess, "run") as run:
                def recognize(*args, **kwargs):
                    self.assertTrue(kwargs["input"].startswith(b"\x89PNG"))
                    events.append("ocr")
                    return lib.subprocess.CompletedProcess(args, 0, b"Part 1")
                run.side_effect = recognize
                result = lib.pdf_pages(path)
            self.assertEqual(events, [0, "ocr", 0, "ocr"])
            self.assertEqual(result["sections"], [[1, "part 1"], [2, "part 1"]])

    def test_progress_reader_does_not_block_ingest_commit(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "library.sqlite"
            writer = lib.open_library(path)
            reader = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
            try:
                lib.initialize(writer, [("KET/a.pdf", 20)])
                writer.execute("PRAGMA busy_timeout=100")
                reader.execute("BEGIN")
                sql = "SELECT status FROM sources"
                self.assertEqual(reader.execute(sql).fetchone(), ("queued",))
                with writer:
                    writer.execute("UPDATE sources SET status='stored'")
                self.assertEqual(reader.execute(sql).fetchone(), ("queued",))
                reader.commit()
                self.assertEqual(reader.execute(sql).fetchone(), ("stored",))
            finally:
                reader.close()
                writer.close()

    def test_cross_page_drafts_are_separate_from_keys(self):
        pages = [(1, "Test 1\nPart 2\nQuestion 6. First line"), (2, "continues\n7. Next\nAnswer key\n6 B")]
        rows = list(search.fragments(pages))
        question = next(x for x in rows if x[4] == "numbered")
        self.assertEqual(question[:6], (1, 2, "test 1", "part 2", "numbered", 6))
        self.assertIn("continues", question[6])
        self.assertEqual(rows[-1][4:6], ("answer_candidate", 6))

    def test_reindex_is_idempotent_and_stays_pending(self):
        db = sqlite3.connect(":memory:")
        db.executescript(search.SCHEMA)
        meta = dict(sha256="abc", kind="pdf", units=1, needs_review=True,
                    pages=[dict(page=1,text="Write a story.")])
        for _ in range(2):
            search.index_meta(db, "abc", "file", meta)
        self.assertEqual(db.execute("SELECT kind,status FROM fragments").fetchall(),
                         [("prompt", "pending")])
        self.assertEqual(db.execute("SELECT count(*) FROM pages").fetchone(), (1,))
        with self.assertRaises(ValueError):
            search.index_meta(db, "wrong", "file", meta)
        db.close()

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
