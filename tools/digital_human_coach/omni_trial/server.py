"""Loopback-only Mia audition. Serve with aiohttp on 127.0.0.1, access_log=None."""
from __future__ import annotations

import asyncio
import base64
import os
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


async def _relay(client, prompt, seconds, *, patient=False, greeting=False):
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

    async def upload():
        nonlocal frames, voiced
        # 40 ms frames. Allow a small initial scheduling burst, and repay up
        # to 3 s of actual network stalls without backing up the microphone.
        credit = 12.0
        last = None
        async for packet in client:
            if (cloud is None or packet.type != WSMsgType.BINARY
                    or len(packet.data) != 1280):
                raise _TrialError("麦克风数据格式异常，请重新接通。")
            now = monotonic()
            credit = min(75.0, credit + (now - (last if last is not None else ready_at)) * 25) - 1
            last = now
            if credit < 0:
                raise _TrialError("音频发送过快，请重新接通。")
            if greeting:
                frames += 1
                if any(abs(v) > 540 for v in memoryview(packet.data).cast("h")[::8]):
                    voiced += 1
            await cloud.send_json({
                "type": "input_audio_buffer.append",
                "audio": base64.b64encode(packet.data).decode("ascii"),
            })

    async def download():
        nonlocal cloud, active, ready_at, turns, played
        connection = connect_qwen(prompt, patient=True) if patient else connect_qwen(prompt)
        async with connection as upstream:
            ready_at = monotonic()
            cloud = upstream
            await client.send_json({"type": "ready"})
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
                    raise _TrialError("实时语音服务暂不可用，请稍后重试。")
                if kind == "input_audio_buffer.speech_started":
                    turns += 1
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
                    active = None
                    if response.get("status") == "failed":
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
            if greeting:
                print(f"Mia call frames={frames} voiced={voiced} turns={turns} sent_ms={played // 48}", flush=True)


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
