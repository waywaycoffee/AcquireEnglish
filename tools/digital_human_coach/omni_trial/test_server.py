"""Loopback integration tests. All provider calls and billing are in memory."""
import asyncio
import base64
import json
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
            if isinstance(event, bytes):
                yield Mock(type=WSMsgType.BINARY, data=event)
            else:
                yield Mock(type=WSMsgType.TEXT, data=json.dumps(event), json=Mock(return_value=event))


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

    async def test_visual_requires_audio_and_throttles_frames(self):
        client = Provider()
        relay = asyncio.create_task(server._relay(client, "lesson", 5, visual=True))
        try:
            self.assertEqual(await asyncio.wait_for(client.sent.get(), 1),
                             {"type": "ready", "visual": True})
            jpeg = bytes.fromhex("ffd80102ffd9")
            for data in (b"MIA" + jpeg, bytes(1280), b"MIA" + jpeg, b"MIA" + jpeg, bytes(1280)):
                client.events.put_nowait(data)
            first, image, last = [await asyncio.wait_for(self.cloud.sent.get(), 1) for _ in range(3)]
            self.assertEqual(first["type"], "input_audio_buffer.append")
            self.assertEqual(image, {"type": "input_image_buffer.append",
                                     "image": base64.b64encode(jpeg).decode()})
            self.assertEqual(last, first)
            self.assertEqual(await asyncio.wait_for(client.sent.get(), 1), {"type": "frame"})
        finally:
            relay.cancel()
            await asyncio.gather(relay, return_exceptions=True)

    async def test_rejected_phone_hint_keeps_voice_and_usage(self):
        client = Provider()
        client.send_bytes = AsyncMock()
        relay = asyncio.create_task(server._relay(client, "test", 5, greeting=True))
        emit = self.cloud.emit

        async def receive(queue):
            return await asyncio.wait_for(queue.get(), 1)

        try:
            await receive(client.sent)  # ready
            await receive(self.cloud.sent)
            await receive(self.cloud.sent)
            emit("input_audio_buffer.speech_started", item_id="a")
            emit("input_audio_buffer.speech_stopped", item_id="a")
            emit("conversation.item.input_audio_transcription.completed", item_id="a", transcript="OK")
            emit("response.created", response={"id": "r"})
            emit("response.audio.delta", response_id="r", delta="AQI=")
            emit("response.audio_transcript.done", response_id="r", transcript="How about you?")
            emit("response.done", response={"id": "r", "status": "completed"})
            while (await receive(client.sent))["type"] != "offer":
                pass
            with patch.object(server, "monotonic", return_value=server.monotonic() + 9):
                client.events.put_nowait({"type": "quiet", "turn": 1})
                # Supply a live microphone packet, then acknowledge the current turn.
                client.events.put_nowait(bytes(1280))
                client.events.put_nowait({"type": "quiet", "turn": 1})
                self.assertEqual((await receive(self.cloud.sent))["type"], "input_audio_buffer.append")
                self.assertEqual((await receive(self.cloud.sent))["type"], "conversation.item.create")
                self.assertEqual((await receive(self.cloud.sent))["type"], "response.create")
            emit("response.created", response={"id": "optional"})
            emit("response.done", response={"id": "optional", "status": "failed"})
            emit("input_audio_buffer.speech_started", item_id="b")
            self.assertEqual(await receive(client.sent), {"type": "clear"})
            self.assertFalse(relay.done())
            ids = [call.args[0]["response"]["id"] for call in self.meter.observe.call_args_list
                   if call.args[0]["type"] == "response.done"]
            self.assertEqual(ids, ["r", "optional"])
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

    async def test_mobile_recovers_from_four_second_stall(self):
        client = Provider()
        relay = asyncio.create_task(server._relay(client, "lesson", 6, greeting=True))
        try:
            await asyncio.wait_for(client.sent.get(), 1)
            client.events.put_nowait(bytes(1280))
            async with asyncio.timeout(2):
                while (await self.cloud.sent.get())["type"] != "input_audio_buffer.append":
                    pass
                with patch.object(server, "monotonic", return_value=server.monotonic() + 4):
                    for _ in range(100):
                        client.events.put_nowait(bytes(1280))
                    for _ in range(100):
                        self.assertEqual((await self.cloud.sent.get())["type"], "input_audio_buffer.append")
        finally:
            relay.cancel()
            await asyncio.gather(relay, return_exceptions=True)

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


class QuietHelpTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.help = server._QuietHelp(False)
        self.cloud = Provider()
        self.clock = self.enterContext(patch.object(server, "monotonic", return_value=100.0))

    def reply(self, number=1, learner="My little secret.", caption="Which one?", *,
              audio=True, status="completed", late=False):
        help_turn = self.help
        key = str(number)
        help_turn.start(number, key)
        help_turn.observe({"type": "input_audio_buffer.speech_stopped", "item_id": key}, number, None)
        asr = {"type": "conversation.item.input_audio_transcription.completed",
               "item_id": key, "transcript": learner}
        if not late:
            help_turn.observe(asr, number, None)
        help_turn.observe({"type": "response.created"}, number, key)
        if audio:
            help_turn.observe({"type": "response.audio.delta", "delta": "AQI="}, number, key)
        help_turn.observe({"type": "response.audio_transcript.done", "transcript": caption}, number, key)
        offer = help_turn.observe({"type": "response.done", "response": {"status": status}}, number, key)
        return help_turn.observe(asr, number, None) if late else offer

    async def quiet(self, when, number=1, stale=0):
        self.clock.return_value = when
        packet = Mock(data=f'{{"type":"quiet","turn":{number}}}')
        await self.help.acknowledge(packet, self.cloud, when - stale)

    def test_requires_a_real_turn_complete_audio_and_caption(self):
        for case in ({"audio": False}, {"learner": ""}, {"caption": ""},
                     {"status": "cancelled"}, {"learner": "Wait, please."},
                     {"learner": "让我想想"}, {"caption": "Take your time."}):
            self.assertIsNone(self.reply(**case))
        self.assertEqual(self.help.offers, 0)

    async def test_wait_for_playback_ack_and_limit_scaffolds(self):
        self.assertEqual(self.reply(late=True), {"type": "offer", "turn": 1, "wait_ms": 8000})
        await self.quiet(107)
        await self.quiet(108, 2)
        await self.quiet(108, "true")
        await self.quiet(108, stale=3)
        self.assertTrue(self.cloud.sent.empty())
        await self.quiet(108)
        await self.quiet(109)
        item = self.cloud.sent.get_nowait()
        self.assertEqual(item["type"], "conversation.item.create")
        content = item["item"]["content"][0]
        self.assertEqual(content["type"], "input_text")
        self.assertNotIn("secret", content["text"])
        self.assertEqual(self.cloud.sent.get_nowait(), {"type": "response.create"})
        self.assertTrue(self.cloud.sent.empty())
        self.assertIsNone(self.help.observe({"type": "response.created"}, 1, "extra"))
        self.assertIsNone(self.help.observe({"type": "response.done", "response": {
            "status": "completed"}}, 1, "extra"))
        self.assertIsNotNone(self.reply(2))
        await self.quiet(118, 2)
        self.assertIsNone(self.reply(3))
        self.assertEqual(self.help.sent, 2)

    async def test_speech_mic_energy_and_expiry_invalidate_pending_help(self):
        self.help = server._QuietHelp(True)
        self.assertEqual(self.reply()["wait_ms"], 12000)
        await self.quiet(110)
        self.help.last_loud = 111.9
        await self.quiet(112)
        await self.quiet(131)
        self.help.start(2, "2")
        await self.quiet(132)
        self.assertTrue(self.cloud.sent.empty())
        self.assertIsNotNone(self.reply(3))
        self.help.start(4, "4")
        await self.quiet(145, 3)
        self.assertTrue(self.cloud.sent.empty())

    async def test_optional_send_failure_does_not_raise_or_retry(self):
        self.cloud.send_json = AsyncMock(side_effect=OSError("provider disconnected"))
        self.reply()
        await self.quiet(108)
        await self.quiet(109)
        self.cloud.send_json.assert_awaited_once()
        self.assertEqual(self.help.failed, 1)
