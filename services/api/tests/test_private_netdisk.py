import json
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, Mock, patch

from fastapi import HTTPException

from app.models import UserLinkCourse
from app.routers import netdisk
from app.services import oss_storage, private_netdisk as private
from app.services.netdisk_play import sign_play


class TestPrivateNetdisk(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.index = Path(folder) / "verified.json"
        self.enterContext(patch.object(private, "index_path", return_value=self.index))
        self.enterContext(patch.object(oss_storage, "oss_configured", return_value=True))
        self.enterContext(patch.object(private.settings, "oss_signed_url_ttl_seconds", 21600))
        self.bucket = self.enterContext(patch.object(oss_storage, "_public_bucket")).return_value
        self.bucket.sign_url.return_value = "https://test.invalid/video.mp4?temporary"
        self.row = UserLinkCourse(
            id=12, user_id=34, external_id="original", source="baidu_netdisk",
            watch_url="/user/original.mp4", title="Sample",
        )
        self.digest = "a" * 64
        self.binding = private.import_fingerprint(self.row)
        self.index.write_text(json.dumps({self.binding: self.digest}))
        self.exp = int(time.time()) + 14400
        self.db = AsyncMock()
        self.result = Mock()
        self.result.scalar_one_or_none.return_value = self.row
        self.db.execute.return_value = self.result

    async def play(self, sig=None):
        return await netdisk.play_netdisk_video(
            12, 34, self.exp, sig or sign_play(12, 34, self.exp), self.db
        )

    async def test_private_redirect_bypasses_baidu_and_public_catalog(self):
        self.row.series_key = "private-unit"
        self.row.episode_index = 1
        with patch.object(private.settings, "oss_public_read", True):
            response = await self.play()
        self.assertEqual(response.status_code, 302)
        self.assertEqual(response.headers["cache-control"], "private, no-store")
        self.assertEqual(response.headers["location"], self.bucket.sign_url.return_value)
        self.bucket.sign_url.assert_called_once_with(
            "GET", f"private/netdisk/v1/{self.binding}/{self.digest}.mp4", 7200,
            params={"response-content-disposition": "inline"}, slash_safe=True,
        )
        self.db.execute.assert_awaited_once()

    async def test_reject_bad_signature_and_missing_owned_row_before_signing(self):
        with self.assertRaises(HTTPException) as invalid:
            await self.play(sig="invalid")
        self.assertEqual(invalid.exception.status_code, 403)
        self.db.execute.assert_not_awaited()
        self.result.scalar_one_or_none.return_value = None
        with self.assertRaises(HTTPException) as missing:
            await self.play()
        self.assertEqual(missing.exception.status_code, 404)
        self.bucket.sign_url.assert_not_called()

    def test_no_reuse_for_another_account_or_replaced_source(self):
        for field, value in (("id", 13), ("user_id", 35), ("watch_url", "/new.mp4"),
                             ("external_id", "replaced"), ("source", "quark_netdisk")):
            with self.subTest(field=field), patch.object(self.row, field, value):
                self.assertIsNone(private.playback_url(self.row, expires=self.exp))
        self.bucket.sign_url.assert_not_called()

    def test_cannot_sign_arbitrary_object_keys(self):
        for raw in ("{", "[]", json.dumps({self.binding: "../another.mp4"})):
            self.index.write_text(raw)
            self.assertIsNone(private.playback_url(self.row, expires=self.exp))
        self.bucket.sign_url.assert_not_called()

    def test_ttl_never_exceeds_original_link(self):
        now = int(time.time())
        self.assertIsNone(private.playback_url(self.row, expires=now - 1))
        private.playback_url(self.row, expires=now + 60)
        ttl = self.bucket.sign_url.call_args.args[2]
        self.assertTrue(0 < ttl <= 60)

    async def test_unmigrated_original_keeps_existing_route(self):
        self.index.unlink()
        with patch.object(netdisk, "_require_openlist"), patch.object(
            netdisk.OpenListClient, "fs_get", new=AsyncMock(
                return_value={"raw_url": "https://test.invalid/source"}
            )
        ):
            response = await self.play()
        self.assertEqual(response.headers["location"], "https://test.invalid/source")
        self.bucket.sign_url.assert_not_called()
