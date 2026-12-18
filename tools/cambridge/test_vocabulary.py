import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock

from tools.cambridge.vocabulary import LEVELS, PREFIX, clean, encode, publish


class VocabularyTest(unittest.TestCase):
    def test_bad_rows(self):
        rows = [{"word": word, "meaning": meaning} for word, meaning in [
            ("adj", "错误"), ("test", ""), ("available", "可用"),
            ("Available", "可用"), ("fashion", "流行弅样")]]
        self.assertEqual(list(clean("ket", rows, {})), [["available", "可用"]])
        self.assertEqual(list(clean("fce", rows, {"fashion": [r"时尚\n[计]"]})),
                         [["fashion", "时尚"]])

    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.storage = Mock()
        self.objects = {}

        def put(key, body, **kwargs):
            self.objects[key] = body

        self.storage.put_bytes.side_effect = put
        self.storage._bucket.return_value.put_object.side_effect = put
        self.storage.object_key_for_relative.side_effect = lambda path: path
        self.storage.get_bytes.side_effect = self.objects.__getitem__
        for level in LEVELS:
            words = [["word" + chr(97+i//10) + chr(97+i%10), "测试"] for i in range(100)]
            (self.folder / f"{level}.json").write_bytes(encode(
                {"level": level, "words": words, "schema": 1, "license": "MIT"}))

    def test_manifest_published_last(self):
        publish(self.folder, self.storage)
        index = json.loads(self.objects[f"{PREFIX}/index.json"])
        for level in LEVELS:
            digest = index[level]
            body = self.objects[f"{PREFIX}/{level}-{digest}.json"]
            self.assertEqual(hashlib.sha256(body).hexdigest(), digest)

    def test_readback_failure_preserves_index(self):
        self.storage.get_bytes.side_effect = lambda path: b"broken"
        with self.assertRaises(RuntimeError):
            publish(self.folder, self.storage)
        self.assertNotIn(f"{PREFIX}/index.json", self.objects)

    def test_wrong_level_aborts_before_upload(self):
        (self.folder / "pet.json").write_bytes((self.folder / "ket.json").read_bytes())
        with self.assertRaises(ValueError):
            publish(self.folder, self.storage)
        self.assertFalse(self.objects)
