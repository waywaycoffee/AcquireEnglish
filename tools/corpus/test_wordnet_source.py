import gzip
import hashlib
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.corpus import chunk_factory as f
from tools.corpus import wordnet_source as wn

SAMPLE = b"""<LexicalResource>
<Lexicon id="oewn" version="2026" citation="fixture" license="https://creativecommons.org/licenses/by/4.0">
<LexicalEntry><Lemma writtenForm="take off" partOfSpeech="v"/>
<Sense id="s1" synset="flight"/><Sense id="s2" synset="remove"/></LexicalEntry>
<LexicalEntry><Lemma writtenForm="remove" partOfSpeech="v"/><Sense id="s3" synset="remove"/></LexicalEntry>
<LexicalEntry><Lemma writtenForm="heavy rain" partOfSpeech="n"/><Sense id="s4" synset="rain"/></LexicalEntry>
<LexicalEntry><Lemma writtenForm="New York" partOfSpeech="n"/><Sense id="s5" synset="place"/></LexicalEntry>
<Synset id="flight"><Definition>leave the ground</Definition></Synset>
<Synset id="remove"><Definition>remove clothing</Definition></Synset>
<Synset id="rain"><Definition>downpour</Definition></Synset>
</Lexicon></LexicalResource>"""


class WordnetIntegration(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        self.src = self.work / "fixture.gz"
        self.src.write_bytes(gzip.compress(SAMPLE))
        for name, val in [
            ("SHA", hashlib.sha256(self.src.read_bytes()).hexdigest()),
            ("TOTAL", (2, 3, 3)),
        ]:
            patcher = patch.object(wn, name, val)
            patcher.start()
            self.addCleanup(patcher.stop)
        wn.install(self.work, self.src)

    def test_multi_sense_and_unfiltered_synonyms(self):
        items = wn.load(self.work)
        self.assertEqual(set(items), {"take off", "heavy rain"})
        self.assertEqual(set(items["take off"]["senses"]), {"s1", "s2"})
        db = sqlite3.connect(self.work / wn.FILE)
        self.addCleanup(db.close)
        self.assertEqual(
            db.execute(
                "select lemma from member where synset_id='remove' order by lemma"
            ).fetchall(),
            [("remove",), ("take off",)],
        )
        self.assertEqual(
            dict(f.grams("Planes took off.", items))["take off"], [(7, 15)]
        )
        self.assertNotIn("take off", dict(f.grams("Take. Off we go.", items)))

    def test_bad_update_keeps_index(self):
        before = wn.load(self.work)
        self.src.write_bytes(b"broken")
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            wn.install(self.work, self.src)
        self.assertEqual(wn.load(self.work), before)

    def test_merge_and_release_boundary(self):
        manifest = self.work / "manifest.json"
        manifest.write_text(
            json.dumps(
                [
                    {
                        "file": "patterns.json",
                        "use": "test",
                        "format": "pattern",
                        "allow": ["test"],
                    }
                ]
            )
        )
        (self.work / "patterns.json").write_text(
            json.dumps(
                {"id": "test", "words": [{"word": "heavy rain", "gloss": "大雨"}]}
            )
        )
        queue, stats = f.scan(self.work, manifest, self.work)
        self.assertEqual(len(queue), 2)
        self.assertEqual(stats["wordnet_queue_overlap"], 1)
        self.assertEqual(
            [(r["phrase"], r["count"]) for r in queue],
            [("heavy rain", 1), ("take off", 0)],
        )
        approved = {
            "phrase": "take off",
            "gloss": "起飞",
            "id": "flight.start",
            "reviewer": "test",
            "status": "approved",
            "scene": "出行",
            "setup": "Our flight is ready.",
            "line": "We [take off] at six.",
            "question": "When does the plane leave?",
        }
        for wrong in [approved, {**approved, "lexical_sense": "s4"}]:
            with self.assertRaisesRegex(ValueError, "lexical sense"):
                f.compile_book(queue, [wrong])
        book = f.compile_book(queue, [{**approved, "lexical_sense": "s1"}])
        self.assertEqual(len(book["words"]), 1)
        for private in ["lexical", "s1", "oewn", "wordnet", "leave the ground"]:
            self.assertNotIn(private, f.dump(book).lower())
        self.assertEqual(queue, f.scan(self.work, manifest, self.work)[0])
