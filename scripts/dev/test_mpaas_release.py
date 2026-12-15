import hashlib
import os
from pathlib import Path
from types import SimpleNamespace as Obj
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import mpaas_release as release


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.src = Path(tmp.name) / "original.apk"
        self.dst = Path(tmp.name) / "unsigned.apk"

    def test_no_credentials(self):
        with patch.dict(os.environ, {}, clear=True), self.assertRaises(release.ReleaseError):
            release.client()

    def test_hosts(self):
        for url in ("http://a.aliyuncs.com", "https://a.aliyuncs.com.host", "https://evilaliyuncs.com"):
            with self.assertRaises(release.ReleaseError):
                release.trusted(url)

    def test_failure_is_terminal(self):
        with self.assertRaises(release.ReleaseError):
            release.poll(lambda: Obj(status=4), 3, {0, 1, 2})

    @patch("mpaas_release.tool", return_value="same")
    @patch("mpaas_release.identity", return_value=("1", 1))
    def test_wrong_artifacts(self, identity, tool):
        with zipfile.ZipFile(self.src, "w") as z:
            z.writestr("lib/arm64-v8a/libapp.so", b"app")
        with self.assertRaises(release.ReleaseError):
            release.validate(self.src, self.src)
        with zipfile.ZipFile(self.dst, "w") as z:
            for marker in release.MARKERS:
                z.writestr(marker, b"marker")
            z.writestr("lib/arm64-v8a/libapp.so", b"different")
        with self.assertRaises(release.ReleaseError):
            release.validate(self.src, self.dst)
        identity.side_effect = [("1", 1), ("1", 2)]
        with self.assertRaises(release.ReleaseError):
            release.validate(self.src, self.dst)
        identity.side_effect = None
        tool.side_effect = ["a", "b"]
        with self.assertRaises(release.ReleaseError):
            release.validate(self.src, self.dst)

    @patch("requests.get")
    @patch("requests.post")
    @patch.dict(os.environ, {"MPAAS_ACCESS_KEY_ID": "fake", "MPAAS_ACCESS_KEY_SECRET": "fake"})
    def test_sdk_requests(self, post, get):
        api = release.client()
        self.src.write_bytes(b"apk")
        def response(data):
            return Obj(body=Obj(result_content=Obj(success=True, data=data)))
        token = Obj(host="https://test.oss-cn-hangzhou.aliyuncs.com", dir="dir/",
                    signature="sig", policy="policy", accessid="id")
        done = Obj(status=3, app_package=release.PACKAGE, before_md_5=release.digest(self.src, "md5"),
                   after_md_5=hashlib.md5(b"protected").hexdigest())
        post.return_value.status_code = 200
        download = get.return_value.__enter__.return_value
        download.status_code = 200
        download.iter_content.return_value = [b"protected"]
        with patch.object(api, "call_api", create=True, side_effect=AssertionError("unexpected API")), \
             patch.object(api, "get_file_token_for_upload_to_msa", return_value=response(token)), \
             patch.object(api, "upload_user_app_to_msa", return_value=response(Obj(id=5))), \
             patch.object(api, "get_user_app_upload_process_in_msa",
                          return_value=response(Obj(status=1, enhance_task_id=7))), \
             patch.object(api, "start_user_app_async_enhance_in_msa", return_value=response(done)) as start, \
             patch.object(api, "get_user_app_enhance_process_in_msa", return_value=response(done)), \
             patch.object(api, "get_user_app_donwload_url_in_msa", return_value=response(Obj(url=token.host))), \
             patch("mpaas_release.client", return_value=api):
            release.cloud(self.src, self.dst, "A"*32)
            self.assertTrue(start.call_args.args[0].use_yshield)
            self.assertEqual(start.call_args.args[0].id, 7)
            self.assertEqual(self.dst.read_bytes(), b"protected")


if __name__ == "__main__":
    unittest.main()
