"""Tests for incremental OSS publishing and index preservation."""
from __future__ import annotations

import hashlib
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from tools.question_bank import oss_publish


class FakeBucket:
    def __init__(self, objects):
        self.objects = objects

    def put_object(self, key, body, headers=None):
        self.objects[key] = bytes(body)


class FakeStorage:
    def __init__(self):
        self.objects: dict[str, bytes] = {}

    def object_exists(self, path):
        return path in self.objects

    def put_bytes(self, path, data, content_type=None):
        self.objects[path] = bytes(data)

    def get_bytes(self, path):
        if path not in self.objects:
            raise KeyError(path)
        return self.objects[path]

    def _bucket(self):
        return FakeBucket(self.objects)

    def object_key_for_relative(self, path):
        return path


class OssPublishTests(unittest.TestCase):
    def test_sync_asset_uploads_once_and_reads_back(self):
        storage = FakeStorage()
        data = b"asset-bytes"
        sha = hashlib.sha256(data).hexdigest()
        name = sha + ".jpg"
        cache: set[str] = set()
        r1 = oss_publish.sync_asset(storage, "p/", name, data, cache)
        self.assertEqual(r1["status"], "uploaded")
        self.assertTrue(r1["readback_ok"])
        r2 = oss_publish.sync_asset(storage, "p/", name, data, cache)
        self.assertEqual(r2["status"], "existing")
        self.assertEqual(storage.objects["p/" + name], data)

    def test_sync_asset_rejects_wrong_name(self):
        storage = FakeStorage()
        with self.assertRaises(ValueError):
            oss_publish.sync_asset(storage, "p/", "0" * 64 + ".jpg", b"x", set())

    def test_write_index_preserves_different_existing(self):
        storage = FakeStorage()
        r1 = oss_publish.write_index(storage, "p/", "fce", b'{"new":1}', {"fce"})
        self.assertEqual(r1["status"], "written")
        self.assertEqual(storage.objects["p/fce.json"], b'{"new":1}')
        r2 = oss_publish.write_index(storage, "p/", "fce", b'{"new":1}', {"fce"})
        self.assertEqual(r2["status"], "unchanged")
        r3 = oss_publish.write_index(storage, "p/", "fce", b'{"other":2}', {"fce"})
        self.assertEqual(r3["status"], "blocked_existing_diff")
        self.assertEqual(storage.objects["p/fce.json"], b'{"new":1}')
        # A level explicitly not preserved can be replaced and is read back.
        r4 = oss_publish.write_index(storage, "p/", "ket", b"{}", {"fce"})
        storage.objects["p/ket.json"] = b"old"
        r5 = oss_publish.write_index(storage, "p/", "ket", b'{"v":2}', {"fce"})
        self.assertEqual(r5["status"], "written")
        self.assertEqual(storage.objects["p/ket.json"], b'{"v":2}')

    def test_publish_level_flow_with_injected_builder(self):
        storage = FakeStorage()
        calls = []

        def fake_build(samples_dir, code, save):
            calls.append(code)
            page = save(b"jpg-" + code.encode(), "jpg")
            audio = save(b"mp3-" + code.encode(), "mp3")
            return {
                "id": code, "name": code,
                "papers": [
                    {"minutes": 60, "audio": [], "script": [],
                     "sections": [{"mode": 3, "pages": [page],
                                   "keys": ["A"]}]},
                    {"minutes": 30, "audio": [audio], "script": [],
                     "sections": [{"mode": 0, "pages": [page],
                                   "keys": ["x"]}]},
                ],
            }

        fake_validation = SimpleNamespace(
            passed=True, sets=oss_publish.LEVEL_SETS["ket"],
            parts_ok=14, parts_total=14, objective_questions=55, errors=[])
        with tempfile.TemporaryDirectory() as td:
            with mock.patch.object(oss_publish.validate, "validate_index",
                                   return_value=fake_validation):
                res = oss_publish.publish_level(
                    "ket", Path(td), storage, work_dir=Path(td) / "work",
                    build_fn=fake_build)
            self.assertEqual(len(calls), 6)
            self.assertEqual(res["index"]["status"], "written")
            self.assertEqual(res["assets_uploaded"], 12)
            self.assertEqual(res["assets_readback_ok"], 12)
            self.assertTrue(storage.object_exists("exam/cambridge/papers/v1/ket.json"))

    def test_invalid_index_blocks_before_upload(self):
        storage = FakeStorage()
        fake_validation = SimpleNamespace(
            passed=False, errors=[SimpleNamespace(line=lambda: "bad")])
        with tempfile.TemporaryDirectory() as td:
            def fake_build(samples_dir, code, save):
                page = save(b"jpg", "jpg")
                return {"id": code, "name": code, "papers": [
                    {"minutes": 60, "audio": [], "script": [],
                     "sections": [{"mode": 3, "pages": [page],
                                   "keys": ["A"]}]}]}
            with mock.patch.object(oss_publish.validate, "validate_index",
                                   return_value=fake_validation):
                with self.assertRaises(ValueError):
                    oss_publish.publish_level(
                        "ket", Path(td), storage,
                        work_dir=Path(td) / "work", build_fn=fake_build)
            self.assertEqual(storage.objects, {})


if __name__ == "__main__":
    unittest.main()