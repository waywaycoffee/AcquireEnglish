"""Loopback integration tests. All provider calls and billing are in memory."""
import asyncio
import base64
import re
import socket
import unittest
from contextlib import asynccontextmanager
from pathlib import Path
from unittest.mock import AsyncMock, Mock, patch

from aiohttp import ClientSession, WSMsgType, WSServerHandshakeError, web

from omni_trial import server


class Provider:
    def __init__(self):
        self.options = []
        self.events = asyncio.Queue()
        self.sent = asyncio.Queue()
        self.closed = asyncio.Event()

    @asynccontextmanager
    async def connect(self, prompt, **options):
        self.options.append(options)
        try:
            yield self
        finally:
            self.closed.set()

    def emit(self, name, **fields):
        self.events.put_nowait({"type": name, **fields})

    async def send_json(self, packet):
        self.sent.put_nowait(packet)
        if packet["type"] == "response.cancel":
            self.emit("response.done", response={"id": "unfinished", "status": "cancelled",
                                                  "usage": {"output_tokens": 4}})

    async def __aiter__(self):
        while True:
            event = await self.events.get()
            yield Mock(type=WSMsgType.TEXT, json=Mock(return_value=event))


class TrialTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.cloud = Provider()
        fake = patch.object(server, "connect_qwen", self.cloud.connect)
        fake.start()
        self.addCleanup(fake.stop)
        billing = patch.object(server, "RealtimeUsage", autospec=True)
        self.meter = billing.start().return_value
        self.addCleanup(billing.stop)
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        self.origin = f"http://127.0.0.1:{port}"
        app = server.create_app("test prompt", Path(__file__).with_name("audio.js"), port)
        self.runner = web.AppRunner(app, access_log=None)
        await self.runner.setup()
        self.addAsyncCleanup(self.runner.cleanup)
        await web.SockSite(self.runner, sock).start()
        self.browser = ClientSession(base_url=self.origin)
        self.addAsyncCleanup(self.browser.close)
        async with self.browser.get("/") as root:
            self.assertEqual(root.status, 200)
            self.assertEqual(root.headers["Cache-Control"], "no-store")
            self.assertIn("frame-ancestors 'none'", root.headers["Content-Security-Policy"])
            page = await root.text()
            self.ticket = re.search(r'name="mia-trial-ticket" content="([A-Za-z0-9_-]+)"', page)[1]
            self.assertEqual(page.count(self.ticket), 1)
            self.assertNotIn("history.replaceState", page)

    async def start(self, ticket=None, **options):
        ws = await self.browser.ws_connect("/call", origin=self.origin)
        self.addAsyncCleanup(ws.close)
        await ws.send_json({"type": "start", "ticket": self.ticket if ticket is None else ticket,
                            **options})
        return ws

    async def test_loopback_security_and_exclusive_call(self):
        for headers in ({"Host": "other.invalid"}, {"Sec-Fetch-Dest": "iframe"},
                        {"Origin": "https://other.invalid"}, {"Sec-Fetch-Site": "cross-site"}):
            async with self.browser.get("/", headers=headers) as response:
                self.assertEqual(response.status, 403)
        for origin in (None, "https://other.invalid"):
            with self.assertRaises(WSServerHandshakeError):
                await self.browser.ws_connect("/call", origin=origin)
        for path in ("/mia.webp", "/audio.js"):
            async with self.browser.get(path) as response:
                self.assertEqual(response.status, 200)
                self.assertNotIn(self.ticket.encode(), await response.read())
        wrong = await self.start("fake")
        self.assertEqual((await wrong.receive_json(timeout=1))["type"], "error")
        ws = await self.start()
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
        self.assertTrue(self.cloud.sent.empty())
        self.assertEqual(self.cloud.options, [{}])
        second = await self.start()
        self.assertEqual((await second.receive_json(timeout=1))["type"], "error")

    async def test_phone_opens_with_text_before_requesting_audio(self):
        # An empty response.create was rejected on the phone before any speech.
        client = Provider()
        client.send_bytes = AsyncMock()
        relay = asyncio.create_task(
            server._relay(client, "test prompt", 3, patient=True, greeting=True)
        )
        try:
            self.assertEqual(await asyncio.wait_for(client.sent.get(), 1), {"type": "ready"})
            initial = await asyncio.wait_for(self.cloud.sent.get(), 1)
            self.assertEqual(initial["type"], "conversation.item.create")
            self.assertEqual(initial["item"]["content"][0]["type"], "input_text")
            self.assertEqual(await asyncio.wait_for(self.cloud.sent.get(), 1),
                             {"type": "response.create"})
            self.cloud.emit("response.created", response={"id": "welcome"})
            self.cloud.emit("response.audio.delta", response_id="welcome", delta="AQI=")
            self.cloud.emit("response.audio_transcript.done", response_id="welcome",
                            transcript="Hi, I'm Mia!")
            self.cloud.emit("response.done", response={"id": "welcome", "status": "completed"})
            self.assertEqual(await asyncio.wait_for(client.sent.get(), 1),
                             {"type": "teacher", "text": "Hi, I'm Mia!"})
            client.send_bytes.assert_awaited_once_with(bytes([1, 2]))
        finally:
            relay.cancel()
            await asyncio.gather(relay, return_exceptions=True)

    async def test_patient_mode(self):
        ws = await self.start(patient=True)
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
        self.assertEqual(self.cloud.options, [{"patient": True}])
        self.assertTrue(self.cloud.sent.empty())

    async def test_patient_requires_literal_true(self):
        ws = await self.start(patient=1)
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "ready"})
        self.assertEqual(self.cloud.options, [{}])

    async def test_speech_interrupt_and_out_of_order_terminal_events(self):
        ws = await self.start()
        await ws.receive_json(timeout=1)
        raw = bytes(1280)
        await ws.send_bytes(raw)
        self.assertEqual(await asyncio.wait_for(self.cloud.sent.get(), 1), {
            "type": "input_audio_buffer.append", "audio": base64.b64encode(raw).decode(),
        })
        emit = self.cloud.emit
        emit("response.created", response={"id": "r1"})
        emit("response.audio.delta", response_id="r1", delta="AQI=")
        emit("input_audio_buffer.speech_started")
        emit("input_audio_buffer.speech_stopped")
        emit("response.audio.delta", response_id="r1", delta="AwQ=")
        emit("response.audio_transcript.done", response_id="r1", transcript="stale")
        emit("response.created", response={"id": "r2"})
        emit("response.done", response={"id": "r1", "status": "cancelled"})
        emit("response.audio.delta", response_id="r1", delta="BQY=")
        emit("response.audio.delta", response_id="r2", delta="Bwg=")
        emit("response.audio_transcript.done", response_id="r2", transcript="Hello")
        emit("response.done", response={"id": "r2", "status": "completed"})
        emit("conversation.item.input_audio_transcription.completed", transcript="Hi")
        self.assertEqual(await ws.receive_bytes(timeout=1), bytes([1, 2]))
        for packet in ({"type": "clear"}, {"type": "listening", "active": True},
                       {"type": "listening", "active": False}):
            self.assertEqual(await ws.receive_json(timeout=1), packet)
        self.assertEqual(await ws.receive_bytes(timeout=1), bytes([7, 8]))
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "teacher", "text": "Hello"})
        self.assertEqual(await ws.receive_json(timeout=1), {"type": "learner", "text": "Hi"})
        await ws.close()
        await asyncio.wait_for(self.cloud.closed.wait(), 1)
        receipts = [call.args for call in self.meter.observe.call_args_list
                    if call.args[0]["type"] == "response.done"]
        self.assertEqual([(evt["response"]["id"], teacher) for evt, teacher in receipts],
                         [("r1", "mia"), ("r2", "mia")])

    async def test_hangup_cancels_generation_and_drains_receipt(self):
        ws = await self.start()
        await ws.receive_json(timeout=1)
        self.cloud.emit("response.created", response={"id": "unfinished"})
        self.cloud.emit("response.audio.delta", response_id="unfinished", delta="AQI=")
        await ws.receive_bytes(timeout=1)
        await ws.close()
        await asyncio.wait_for(self.cloud.closed.wait(), 1)
        await asyncio.sleep(.02)
        self.assertEqual(self.meter.observe.call_args.args[0]["response"]["usage"],
                         {"output_tokens": 4})
        self.meter.close.assert_awaited_once()

    async def test_brief_network_stall_can_deliver_a_batch(self):
        ws = await self.start()
        await ws.receive_json(timeout=1)
        await ws.send_bytes(bytes(1280))
        await asyncio.wait_for(self.cloud.sent.get(), 1)
        with patch.object(server, "monotonic", return_value=server.monotonic() + 1):
            for _ in range(25):
                await ws.send_bytes(bytes(1280))
            async with asyncio.timeout(2):
                for _ in range(25):
                    packet = await self.cloud.sent.get()
                    self.assertEqual(packet["type"], "input_audio_buffer.append")
        await ws.close()

    async def test_rate_limit(self):
        ws = await self.start()
        await ws.receive_json(timeout=1)
        for _ in range(18):
            await ws.send_bytes(bytes(1280))
        self.assertEqual((await ws.receive_json(timeout=1))["type"], "error")

    async def test_wall_clock_budget_is_shared(self):
        ws = await self.start()
        await ws.receive_json(timeout=1)
        with patch.object(server, "monotonic", return_value=10**12):
            await ws.close()
            await asyncio.wait_for(self.cloud.closed.wait(), 1)
            await asyncio.sleep(.02)
        second = await self.start()
        self.assertIn("总时长", (await second.receive_json(timeout=1))["text"])

    async def test_call_deadline(self):
        with patch.object(server, "_CALL_SECONDS", .06):
            ws = await self.start()
            self.assertEqual((await ws.receive_json(timeout=1))["type"], "ready")
            self.assertIn("试音时长", (await ws.receive_json(timeout=1))["text"])
            self.assertEqual((await ws.receive_json(timeout=1))["type"], "closed")
