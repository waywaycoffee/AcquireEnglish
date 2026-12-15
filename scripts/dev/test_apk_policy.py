from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from apk_policy import inspect_apk


class PackagePolicyTest(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "sample.apk"
        with ZipFile(self.path, "w") as archive:
            for name in ("AndroidManifest.xml", "classes.dex", "lib/arm64-v8a/libapp.so"):
                archive.writestr(name, b"placeholder")

    def test_media_library_pem_labels_are_not_private_keys(self):
        with ZipFile(self.path, "a") as archive:
            archive.writestr("lib/arm64-v8a/libmpv.so", b"-----BEGIN PRIVATE KEY-----\\0")
        inspect_apk(self.path)

    def test_split_key_detected(self):
        with ZipFile(self.path, "a") as archive:
            archive.writestr("assets/data", b" " * (1024 * 1024 - 4) + b"sk-" + b"A" * 40)
        with self.assertRaises(ValueError):
            inspect_apk(self.path)

    def test_private_paths(self):
        for name in ("assets/.env.prod", "assets/key.properties", "assets/app.dart",
                     "assets/MY.KEYSTORE", "assets/../x", "assets/upload.jks"):
            with self.subTest(name=name):
                path = self.path.with_name("bad.apk")
                path.write_bytes(self.path.read_bytes())
                with ZipFile(path, "a") as archive:
                    archive.writestr(name, b"x")
                with self.assertRaises(ValueError):
                    inspect_apk(path)


if __name__ == "__main__":
    unittest.main()
