"""Loopback-only Mia audition. Serve with aiohttp on 127.0.0.1, access_log=None."""
from __future__ import annotations

import asyncio
import base64
import json
import os
import re
import secrets
from contextlib import suppress
from pathlib import Path
from time import monotonic

from aiohttp import WSMsgType, web

from agent.qwen_realtime import connect_qwen, greet
from agent.realtime_usage import RealtimeUsage

_ROOT = Path(__file__).resolve().parent
_CALL_SECONDS = 300
_TOTAL_SECONDS = 900


class _TrialError(Exception):
    """Only fixed messages in this module may reach the browser."""


_PAUSE = re.compile(
    r"\b(?:wait|pause|stop|hold on|one moment|give me (?:a|one) (?:minute|second)|"
    r"let me (?:think|finish)|no more|that's all|i(?:'m| am) (?:done|finished)|"
    r"goodbye|bye|see you|end the (?:call|lesson)|take your time|i(?:'ll| will) wait)\b"
    r"|等一下|等一等|等等|等我|先停|停一下|暂停|别问|让我想|我想想|慢慢想|不用了|不聊了|不说了|再见|拜拜|结束|下课|挂断",
    re.I,
)

_HELP_TEXT = (
    "The learner paused after your last reply. Stay on that exact topic. "
    "Say just one short, easier example OR offer two concrete choices in simple English. "
    "Do not repeat your question, greet again or mention the silence. Then wait."
)


class _QuietHelp:
    """One optional scaffold per real spoken turn. Never retain transcripts."""

    def __init__(self, patient):
        self.wait = 12 if patient else 8
        self.offers = self.sent = self.failed = 0
        self.synthetic = set()
        self.help_errors_until = 0.0
        self.last_loud = -1.0
        self.start(0, None)

    def start(self, turn, item):
        self.turn, self.item = turn, item
        self.stopped = self.heard = self.blocked = False
        self.audio = self.caption = self.complete = False
        self.response = self.offered = None
        self.pending = False

    def observe(self, event, turn, rid):
        kind = event.get("type")
        item = event.get("item_id")
        if kind == "response.created":
            self.offered = None
            if self.pending:
                self.synthetic.add(rid)
                self.pending = False
            elif self.stopped and self.response is None:
                self.response = rid
            elif self.response is not None and self.response != rid:
                self.blocked = True
        elif kind == "input_audio_buffer.speech_stopped" and turn:
            if item and self.item and item != self.item:
                return
            self.item = item or self.item
            self.stopped = True
        elif kind == "conversation.item.input_audio_transcription.completed" and turn:
            if item and self.item and item != self.item:
                return
            # A late caption is usable only if it identifies the same utterance.
            if self.complete and (not item or item != self.item):
                return
            self.item = item or self.item
            text = (event.get("transcript") or "").strip()
            self.heard = any(c.isalpha() or c.isdigit() for c in text)
            if not self.heard or _PAUSE.search(text.replace("’", "'")):
                self.blocked = True
                self.offered = None
        elif rid and rid == self.response and not self.complete:
            if kind == "response.audio.delta" and event.get("delta"):
                self.audio = True
            elif kind == "response.audio_transcript.done":
                text = (event.get("transcript") or "").strip()
                self.caption = bool(text)
                if _PAUSE.search(text.replace("’", "'")):
                    self.blocked = True
            elif kind == "response.done":
                self.complete = True
                if (event.get("response") or {}).get("status") != "completed":
                    self.blocked = True
        if (self.complete and self.heard and self.audio and self.caption
                and not self.blocked and self.offered is None and self.sent < 2):
            self.blocked = True
            self.offers += 1
            self.offered = monotonic()
            return {"type": "offer", "turn": self.turn, "wait_ms": self.wait * 1000}

    async def acknowledge(self, packet, cloud, last_mic):
        if self.offered is None or last_mic is None:
            return
        try:
            ack = json.loads(packet.data)
        except (ValueError, RecursionError):
            return
        now = monotonic()
        if (not isinstance(ack, dict) or type(ack.get("turn")) is not int
                or ack != {"type": "quiet", "turn": self.turn}
                or not self.wait <= now - self.offered <= 30
                or now - last_mic > .45 or now - self.last_loud < .8):
            return
        self.offered = None
        self.sent += 1
        self.pending = True
        # Rejecting the text and response request can yield two errors.
        self.help_errors_until = now + 2
        try:
            await cloud.send_json({
                "type": "conversation.item.create",
                "item": {"type": "message", "role": "user", "content": [
                    {"type": "input_text", "text": _HELP_TEXT}
                ]},
            })
            if self.pending:
                await cloud.send_json({"type": "response.create"})
        except Exception:
            self.failed += 1
            self.pending = False


async def _relay(client, prompt, seconds, *, patient=False, greeting=False, visual=False):
    meter = RealtimeUsage(
        os.getenv("QWEN_REALTIME_MODEL", "qwen-audio-3.1-realtime-flash").strip(),
        os.getenv("QWEN_REALTIME_URL", ""),
    )
    cloud = None
    active = None
    ready_at = monotonic()
    discarded = set()
    closing = False
    # Only operational counters. Do not log any audio, text, identity or headers.
    frames = voiced = turns = played = 0
    images = visual_replies = 0
    help_turn = _QuietHelp(patient) if greeting else None

    async def upload():
        nonlocal frames, voiced, images
        # 40 ms frames. Allow a small initial scheduling burst, and repay up
        # to 3 s of actual network stalls without backing up the microphone.
        credit = 12.0
        # Recover a bounded burst only after an observed gap in a mobile call.
        # Keep the initial and sustained rate limits unchanged.
        burst_limit = 75.0
        last = None
        last_image = float("-inf")
        async for packet in client:
            if (visual and packet.type == WSMsgType.BINARY and
                    packet.data.startswith(b"MIA\xff\xd8") and packet.data.endswith(b"\xff\xd9")):
                now = monotonic()
                if (cloud is None or last is None or now - last > 1 or
                        now - last_image < 4.9 or closing):
                    continue
                last_image = now
                await cloud.send_json({"type": "input_image_buffer.append",
                                       "image": base64.b64encode(packet.data[3:]).decode("ascii")})
                images += 1
                await client.send_json({"type": "frame"})
                continue
            if help_turn and packet.type == WSMsgType.TEXT:
                if cloud is not None and not active and not closing:
                    await help_turn.acknowledge(packet, cloud, last)
                continue
            if (cloud is None or packet.type != WSMsgType.BINARY
                    or len(packet.data) != 1280):
                print("Mia rejected packet format", flush=True)
                raise _TrialError("麦克风数据格式异常，请重新接通。")
            now = monotonic()
            if help_turn and last is not None and now - last > 1.2:
                help_turn.offered = None  # Muted or stalled capture.
            elapsed = now - (last if last is not None else ready_at)
            if greeting and last is not None and elapsed >= 2.5:
                burst_limit = min(250.0, max(burst_limit, 12 + elapsed * 25))
            credit = min(burst_limit, credit + elapsed * 25) - 1
            if credit < 75:
                burst_limit = 75.0
            last = now
            if credit < 0:
                print("Mia rejected audio burst", flush=True)
                raise _TrialError("音频发送过快，请重新接通。")
            if help_turn:
                frames += 1
                if any(abs(v) > 540 for v in memoryview(packet.data).cast("h")[::8]):
                    voiced += 1
                    help_turn.last_loud = now
            await cloud.send_json({
                "type": "input_audio_buffer.append",
                "audio": base64.b64encode(packet.data).decode("ascii"),
            })

    async def download():
        nonlocal visual_replies
        nonlocal cloud, active, ready_at, turns, played
        connection = connect_qwen(prompt, patient=True) if patient else connect_qwen(prompt)
        async with connection as upstream:
            ready_at = monotonic()
            cloud = upstream
            await client.send_json({"type": "ready", "visual": True} if visual else {"type": "ready"})
            if greeting:
                await greet(upstream)
            async for packet in upstream:
                if packet.type != WSMsgType.TEXT:
                    break
                event = packet.json()
                meter.observe(event, "mia")
                kind = event.get("type")
                response = event.get("response") or {}
                rid = event.get("response_id") or response.get("id")
                if visual and kind == "response.done":
                    usage = response.get("usage") or {}
                    details = usage.get("input_tokens_details") or usage.get("input_token_details") or {}
                    if not isinstance(details, dict):
                        details = {}
                    if any(
                        isinstance(details.get(k), int) and details[k] > 0
                        for k in ("image_tokens", "video_tokens")
                    ):
                        visual_replies += 1
                    print(f"Mia vision forwarded={images} visual_replies={visual_replies}", flush=True)
                if closing:
                    if kind == "response.done" and (not rid or rid == active):
                        return
                    continue
                if kind == "error":
                    if greeting:
                        error = event.get("error") or {}
                        code = str(error.get("code") or error.get("type") or "unknown")
                        safe = code.replace("_", "").replace(".", "").replace("-", "")
                        print("Mia upstream error", code if safe.isalnum() and len(code)<64 else "unknown", flush=True)
                    if help_turn and (help_turn.pending or active in help_turn.synthetic
                                      or monotonic() < help_turn.help_errors_until):
                        help_turn.failed += 1
                        help_turn.pending = False
                        if active in help_turn.synthetic:
                            discarded.add(active)
                            active = None
                        continue
                    raise _TrialError("实时语音服务暂不可用，请稍后重试。")
                if kind == "input_audio_buffer.speech_started":
                    turns += 1
                    if help_turn:
                        help_turn.start(turns, event.get("item_id"))
                    if active:
                        discarded.add(active)
                    await client.send_json({"type": "clear"})
                    await client.send_json({"type": "listening", "active": True})
                elif kind == "input_audio_buffer.speech_stopped":
                    await client.send_json({"type": "listening", "active": False})
                elif kind == "conversation.item.input_audio_transcription.completed":
                    if text := (event.get("transcript") or "").strip():
                        await client.send_json({"type": "learner", "text": text})
                elif kind == "response.created":
                    active = rid
                elif kind == "response.done":
                    # A delayed completion for the interrupted response cannot
                    # cancel its successor. Local audio may still be playing.
                    if rid and rid != active:
                        continue
                    rid = rid or active
                    optional = help_turn and (help_turn.pending or active in help_turn.synthetic)
                    active = None
                    if optional:
                        help_turn.pending = False
                        if response.get("status") == "failed":
                            help_turn.failed += 1
                        continue
                    if response.get("status") == "failed":
                        print("Mia response failed", flush=True)
                        raise _TrialError("老师未能完成这次回复，请重新接通。")
                elif kind in {"response.audio.delta", "response.audio_transcript.done"}:
                    if (rid or active) in discarded or (rid and active and rid != active):
                        continue
                    if kind == "response.audio.delta":
                        pcm = base64.b64decode(event.get("delta") or "", validate=True)
                        if pcm:
                            played += len(pcm)
                            await client.send_bytes(pcm)
                    elif text := (event.get("transcript") or "").strip():
                        await client.send_json({"type": "teacher", "text": text})

                if help_turn and (offer := help_turn.observe(event, turns, rid or active)):
                    try:
                        await client.send_json(offer)
                    except Exception:
                        help_turn.offered = None
                        help_turn.failed += 1

    up = asyncio.create_task(upload())
    down = asyncio.create_task(download())
    try:
        done, _ = await asyncio.wait(
            (up, down), timeout=seconds, return_when=asyncio.FIRST_COMPLETED,
        )
        if not done:
            raise _TrialError("本次试音时长已用完。")
        for task in done:
            task.result()
    finally:
        closing = True
        up.cancel()
        # Give a cancelled reply a brief chance to return its final usage.
        try:
            if cloud is not None and active and not down.done():
                with suppress(Exception):
                    async with asyncio.timeout(.6):
                        await cloud.send_json({"type": "response.cancel"})
                        await asyncio.shield(down)
        finally:
            down.cancel()
            await asyncio.gather(up, down, return_exceptions=True)
            await meter.close()
            if help_turn:
                print(f"Mia call visual={visual} images={images} replies_with_visual_tokens={visual_replies} frames={frames} voiced={voiced} turns={turns} sent_ms={played // 48} "
                      f"offers={help_turn.offers} nudges={help_turn.sent} failed={help_turn.failed}", flush=True)


def create_app(prompt: str, portrait: Path, port: int = 18778) -> web.Application:
    host = f"127.0.0.1:{port}"
    origin = f"http://{host}"
    ticket = secrets.token_urlsafe(32)
    index = (_ROOT / "index.html").read_text(encoding="utf-8")
    script = (_ROOT / "audio.js").read_bytes()
    image = Path(portrait).read_bytes()
    current = None
    remaining = float(_TOTAL_SECONDS)

    @web.middleware
    async def local_only(request, handler):
        if (request.remote != "127.0.0.1" or request.headers.getall("Host", []) != [host]
                or request.headers.getall("Origin", [origin]) != [origin]
                or request.headers.get("Sec-Fetch-Site", "none") not in {"same-origin", "none"}
                or request.query_string):
            raise web.HTTPForbidden()
        return await handler(request)

    async def headers(request, response):
        response.headers.update({
            "X-Content-Type-Options": "nosniff",
            "X-Frame-Options": "DENY",
            "Cross-Origin-Resource-Policy": "same-origin",
            "Cross-Origin-Opener-Policy": "same-origin",
            "Referrer-Policy": "no-referrer",
            "Cache-Control": "no-store",
            "Permissions-Policy": "microphone=(self), camera=(), geolocation=()",
        })

    async def home(request):
        if request.headers.get("Sec-Fetch-Dest", "document") != "document":
            raise web.HTTPForbidden()
        nonce = secrets.token_urlsafe(18)
        # The ticket never appears in a URL, request log or browser history.
        meta = f'<meta name="mia-trial-ticket" content="{ticket}">'
        page = (index.replace("<style>", f'<style nonce="{nonce}">')
                .replace("<script>", f'<script nonce="{nonce}">')
                .replace("</head>", meta + "</head>"))
        policy = (
            "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; "
            f"script-src 'self' 'nonce-{nonce}'; style-src 'nonce-{nonce}'; "
            f"worker-src 'self'; img-src 'self'; connect-src 'self' ws://{host}"
        )
        return web.Response(text=page, content_type="text/html",
                            headers={"Content-Security-Policy": policy})

    async def asset(request):
        if request.path == "/audio.js":
            return web.Response(body=script, content_type="text/javascript")
        return web.Response(body=image, content_type="image/webp")

    async def call(request):
        nonlocal current, remaining
        if request.headers.getall("Origin", []) != [origin]:
            raise web.HTTPForbidden()
        ws = web.WebSocketResponse(heartbeat=15, max_msg_size=2048, compress=False)
        await ws.prepare(request)
        try:
            first = await ws.receive_json(timeout=5)
            if (not isinstance(first, dict) or first.get("type") != "start"
                    or not isinstance(first.get("ticket"), str)
                    or not secrets.compare_digest(first["ticket"].encode(), ticket.encode())):
                raise _TrialError("试音凭证失效，请刷新页面。")
            if current is not None:
                raise _TrialError("已有试音通话，请先挂断。")
            if remaining <= 0:
                raise _TrialError("本次试音总时长已用完。")
            current = ws
            started = monotonic()
            try:
                await _relay(ws, prompt, min(_CALL_SECONDS, remaining),
                             patient=first.get("patient") is True)
            finally:
                remaining -= monotonic() - started
                current = None
        except Exception as exc:
            text = str(exc) if isinstance(exc, _TrialError) else "无法连接实时老师，请稍后重试。"
            with suppress(Exception):
                await ws.send_json({"type": "error", "text": text})
        finally:
            with suppress(Exception):
                await ws.send_json({"type": "closed"})
            await ws.close()
        return ws

    async def shutdown(app):
        if current is not None:
            await current.close(code=1001)

    app = web.Application(middlewares=[local_only])
    app.on_response_prepare.append(headers)
    app.on_shutdown.append(shutdown)
    app.router.add_get("/", home)
    app.router.add_get("/audio.js", asset)
    app.router.add_get("/mia.webp", asset)
    app.router.add_get("/call", call, allow_head=False)
    return app


def main():
    from agent.qwen_realtime import OMNI_FLASH, session_options
    from agent.realtime_usage import record_usage_async

    if not os.getenv("DASHSCOPE_API_KEY", "").strip() or record_usage_async is None:
        raise SystemExit("Configure the ECS key and shared usage ledger before launch.")
    _, model, options = session_options("", os.environ)
    if model != OMNI_FLASH or options["audio"]["output"]["voice"] != "Jennifer":
        raise SystemExit("The Mia audition page requires Qwen 3.8 Omni Flash and Jennifer.")
    default = _ROOT.parents[2] / "apps/mobile/assets/img/digital_human/mia/teacher_waist.webp"
    portrait = Path(os.environ.get("MIA_TRIAL_PORTRAIT", default))
    prompt = (
        "You are Mia, a kind English tutor for a child. Speak warmly in simple American English. "
        "Keep replies under two short sentences. Let the learner finish, including hesitation "
        "and self-correction. If interrupted, stop and follow their new idea, without a keyword. "
        "If stuck give a one-word clue or a short starter. Acknowledge the meaning first. "
        "On a clear grammar or vocabulary error gently explain one correction and recast it once. "
        "Ask at most one new question. No scores."
    )
    web.run_app(create_app(prompt, portrait), host="127.0.0.1", port=18778, access_log=None)


if __name__ == "__main__":
    main()
