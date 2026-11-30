import json

import pytest
from websockets.asyncio.server import serve

from app.services.deeptutor import DeepTutorUnavailable, ask


@pytest.mark.asyncio
@pytest.mark.parametrize("terminal_status", ["completed", "failed"])
async def test_deeptutor_turn(terminal_status):
    messages = [{"role": "user", "content": "Explain this sentence."}]

    async def engine(socket):
        request = json.loads(await socket.recv())
        assert request["type"] == "start_turn"
        assert request["protocol_version"] == "2.0"
        assert request["capability"] == "chat"
        assert json.loads(request["content"]) == messages
        for chunk in ("English ", "example"):
            await socket.send(json.dumps({"type": "content", "content": chunk}))
        await socket.send(json.dumps({
            "type": "done",
            "metadata": {"status": terminal_status},
        }))

    async with serve(engine, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        url = f"ws://127.0.0.1:{port}/ws"
        if terminal_status == "completed":
            assert await ask(url, messages) == "English example"
        else:
            with pytest.raises(DeepTutorUnavailable):
                await ask(url, messages)
