"""Private mobile route tests. Fake authentication and audio, no external services."""
import asyncio
import os
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

from aiohttp import WSServerHandshakeError
from aiohttp.test_utils import TestClient, TestServer

from omni_trial import mobile

_ENV = {
    "MIA_TRIAL_USER_ID": "42",
    "QWEN_REALTIME_MODEL": "qwen3.8-omni-flash-realtime",
    "QWEN_REALTIME_VOICE": "Jennifer",
    "QWEN_REALTIME_URL": "wss://example.cn-beijing.maas.aliyuncs.com/api-ws/v1/realtime",
}
_HEADERS = {"X-Forwarded-Proto": "https", "Authorization": "Bearer fake"}
_PATH = "/api/coach/mia-realtime"


class MobileTrialTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.enterContext(patch.dict(os.environ, _ENV, clear=True))
        factory = self.enterContext(patch.object(mobile, "ClientSession"))
        self.auth = factory.return_value.__aenter__.return_value
        self.auth.get = MagicMock()
        self.result = self.auth.get.return_value.__aenter__.return_value
        self.result.status = 200
        self.result.json = AsyncMock(return_value={"id": 42})
        self.calls = []
        self.drain = 0

        async def relay(ws, prompt, seconds, **options):
            self.calls.append((prompt, seconds, options))
            await ws.send_json({"type": "ready"})
            async for _ in ws:
                pass
            await asyncio.sleep(self.drain)

        self.enterContext(patch.object(mobile, "_relay", relay))

    async def client(self):
        browser = TestClient(TestServer(mobile.create_mobile_app("prompt")))
        self.addAsyncCleanup(browser.close)
        await browser.start_server()
        return browser

    async def refused(self, browser, status, path=_PATH, headers=_HEADERS):
        with self.assertRaises(WSServerHandshakeError) as exc:
            await browser.ws_connect(path, headers=headers)
        self.assertEqual(exc.exception.status, status)

    async def start(self, browser, patient=False):
        ws = await browser.ws_connect(_PATH, headers=_HEADERS)
        await ws.send_json({"type": "start", "patient": patient})
        return ws

    def test_configuration_fails_closed(self):
        for key, value in (("MIA_TRIAL_USER_ID", ""), ("MIA_TRIAL_USER_ID", "1,2"),
                           ("MIA_TRIAL_USER_ID", "0"), ("QWEN_REALTIME_VOICE", "other"),
                           ("QWEN_REALTIME_MODEL", "other")):
            with patch.dict(os.environ, {key: value}), self.assertRaises(ValueError):
                mobile.create_mobile_app("prompt")

    async def test_rejects_plaintext_query_and_missing_bearer_before_auth(self):
        browser = await self.client()
        await self.refused(browser, 403, headers={**_HEADERS, "X-Forwarded-Proto": "http"})
        await self.refused(browser, 403, path=_PATH + "?test=1")
        await self.refused(browser, 401, headers={"X-Forwarded-Proto": "https"})
        self.auth.get.assert_not_called()

    async def test_local_auth_never_follows_redirects_and_matches_integer_id(self):
        browser = await self.client()
        self.result.status = 302
        await self.refused(browser, 503)
        self.auth.get.assert_called_once_with(
            "http://127.0.0.1:5200/api/auth/me", headers={"Authorization": "Bearer fake"},
            allow_redirects=False,
        )
        self.result.status = 401
        await self.refused(browser, 401)
        self.result.status = 200
        for invalid in (43, "42", None, True):
            self.result.json.return_value = {"id": invalid}
            await self.refused(browser, 403)
        self.assertFalse(self.calls)

    async def test_second_trial_user_explicit_only(self):
        for invalid in ("", "0", "*", "43,44", "-1"):
            with patch.dict(os.environ, {"MIA_TRIAL_SECOND_USER_ID": invalid}), self.assertRaises(ValueError):
                mobile.create_mobile_app("prompt")
        for uid in (42, 43):
            with patch.dict(os.environ, {"MIA_TRIAL_SECOND_USER_ID": "43"}):
                browser = await self.client()
            self.result.json.return_value = {"id": 44}
            await self.refused(browser, 403)
            self.result.json.return_value = {"id": uid}
            ws = await self.start(browser, True)
            self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
            await ws.close()

    async def test_valid_start_exclusive_greeting_and_fast_redial(self):
        browser = await self.client()
        self.drain = .08
        ws = await self.start(browser, True)
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
        prompt, seconds, options = self.calls[0]
        self.assertEqual(prompt, "prompt")
        self.assertTrue(0 < seconds <= 300)
        self.assertEqual(options, {"patient": True, "greeting": True})
        await self.refused(browser, 409)
        await ws.close()
        second = await self.start(browser)
        self.assertEqual(await second.receive_json(timeout=1), {"type": "ready"})
        self.assertEqual(self.calls[-1][2], {"patient": False, "greeting": True})
        await second.close()

    async def test_daily_lesson_requires_explicit_visual_opt_in(self):
        browser = await self.client()
        for visual in (False, True):
            ws = await browser.ws_connect(_PATH, headers=_HEADERS)
            await ws.send_json({"type": "start", "scenario": "lesson", "topic": "driver",
                                **({"visual": True} if visual else {})})
            self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
            prompt, _, options = self.calls[-1]
            self.assertIn("driver", prompt)
            self.assertIs(options["visual"], visual)
            self.assertEqual("most recent image" in prompt, visual)
            for detail in ("clothing color", "visible facial movements", "extended fingers"):
                self.assertEqual(detail in prompt, visual)
            self.assertEqual("voice only" in prompt, not visual)
            await ws.close()

    async def test_cafe_uses_same_prompt_for_both_turn_settings(self):
        browser = await self.client()
        for patient in (False, True):
            ws = await browser.ws_connect(_PATH, headers=_HEADERS)
            await ws.send_json({"type": "start", "patient": patient, "scenario": "cafe"})
            self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
            prompt, seconds, options = self.calls[-1]
            self.assertEqual(prompt, mobile.CAFE_PROMPT)
            self.assertTrue(0 < seconds <= 90)
            self.assertEqual(options, {"patient": patient, "greeting": True})
            await ws.close()

    async def test_unknown_scenario_never_opens_audio(self):
        browser = await self.client()
        ws = await browser.ws_connect(_PATH, headers=_HEADERS)
        await ws.send_json({"type": "start", "scenario": "other"})
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "error")
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "closed")
        self.assertFalse(self.calls)

    async def test_invalid_start_never_opens_audio(self):
        browser = await self.client()
        ws = await self.start(browser, 1)
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "error")
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "closed")
        self.assertFalse(self.calls)
        await ws.close()

    async def test_course_duration_and_remaining_time(self):
        browser = await self.client()
        for minutes in (5, 10, 15, 20):
            for seconds in (minutes * 60, 37):
                ws = await browser.ws_connect(_PATH, headers=_HEADERS)
                await ws.send_json({"type": "start", "scenario": "lesson", "topic": "pose",
                                    "minutes": minutes, "remaining_seconds": seconds})
                self.assertEqual((await ws.receive_json(timeout=1))["type"], "ready")
                self.assertTrue(seconds - 1 < self.calls[-1][1] <= seconds)
                await ws.close()

    async def test_reject_invalid_minutes_and_remainders(self):
        browser = await self.client()
        for minutes, seconds in ((30, 1), (True, 1), (5, 301), (20, 0), (15, True), ("5", 20)):
            ws = await browser.ws_connect(_PATH, headers=_HEADERS)
            await ws.send_json({"type": "start", "scenario": "lesson", "topic": "test",
                                "minutes": minutes, "remaining_seconds": seconds})
            self.assertEqual((await ws.receive_json(timeout=1))["type"], "error")
            await ws.close()
        self.assertFalse(self.calls)

    async def test_deadline_allows_next_call(self):
        browser = await self.client()
        ws = await browser.ws_connect(_PATH, headers=_HEADERS)
        await ws.send_json({"type": "start", "scenario": "lesson", "topic": "test",
                            "minutes": 20, "remaining_seconds": 1})
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "ready")
        self.assertEqual((await ws.receive_json(timeout=2))["type"], "error")
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "closed")
        await ws.close()
        next_call = await self.start(browser)
        self.assertEqual((await next_call.receive_json(timeout=1))["type"], "ready")
        await next_call.close()
