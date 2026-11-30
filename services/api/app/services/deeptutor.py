"""Server-side adapter for DeepTutor's version 2 turn protocol."""

import asyncio
import json
from websockets.asyncio.client import connect
from websockets.exceptions import WebSocketException

from app.config import settings


def endpoint() -> str:
    return settings.deeptutor_ws_url.strip()


class DeepTutorUnavailable(RuntimeError):
    pass


async def ask(url: str, messages: list[dict[str, str]]) -> str:
    # Each request starts a separate upstream session. Only the history
    # supplied for this app conversation is carried to the next turn.
    chunks: list[str] = []
    size = 0
    try:
        async with asyncio.timeout(43):
            async with connect(url, open_timeout=5, close_timeout=1) as socket:
                await socket.send(json.dumps({
                    "type": "start_turn",
                    "protocol_version": "2.0",
                    "capability": "chat",
                    "tools": [],
                    "content": json.dumps(messages, ensure_ascii=False),
                }))
                async for raw in socket:
                    event = json.loads(raw)
                    kind = event.get("type")
                    if kind in {"protocol_error", "error", "user_question"}:
                        raise DeepTutorUnavailable()
                    if kind == "content" and isinstance(event.get("content"), str):
                        chunk = event["content"]
                        size += len(chunk)
                        if size > 24_000:
                            raise DeepTutorUnavailable()
                        chunks.append(chunk)
                    if kind == "done":
                        status = (event.get("metadata") or {}).get("status")
                        reply = "".join(chunks).strip()
                        if reply and status in {None, "completed"}:
                            return reply
                        break
    except (TimeoutError, OSError, WebSocketException, ValueError) as exc:
        raise DeepTutorUnavailable() from exc
    raise DeepTutorUnavailable()
