import asyncio
import json
import sys
from types import SimpleNamespace

import pytest

from app.providers import qwen_audio_tts as tts


def test_plus_voice_routes_before_generic_v31():
    for voice in tts.PLUS_VOICES:
        assert voice in tts.BILINGUAL_VOICES
        assert tts.model_for_voice(voice) == "qwen-audio-3.1-tts-plus"
    assert tts.model_for_voice("longshu_v3.1") == "qwen-audio-3.1-tts-flash"
    assert tts.PERSONA_VOICES["mia"] == "longanfengyue_v3.1"
    assert tts.model_for_voice(tts.PERSONA_VOICES["mia"]) == "qwen-audio-3.1-tts-plus"
    assert tts.PERSONA_VOICES["leo"] == "xunanchuan_v3.1"


@pytest.mark.parametrize("failed", [False, True])
def test_plus_websocket_request_and_no_model_fallback(monkeypatch, tmp_path, failed):
    requests = []

    class Socket:
        async def __aenter__(self):
            return self
        async def __aexit__(self, *args):
            pass
        async def send(self, event):
            requests.append(json.loads(event))
        async def recv(self):
            return json.dumps({"header": {"event": "task-started"}})
        def __aiter__(self):
            return self.frames()
        async def frames(self):
            if failed:
                yield json.dumps({"header": {"event": "task-failed"}})
            else:
                yield b"test-mp3"
                yield json.dumps({"header": {"event": "task-finished"}})

    def connect(*args, **kwargs):
        assert 0 < kwargs['close_timeout'] <= .15
        return Socket()

    monkeypatch.setitem(sys.modules, "websockets.asyncio.client", SimpleNamespace(connect=connect))
    output = tmp_path / "speech.mp3"
    call = tts.QwenAudioTts("test-key").synthesize("Hello.", str(output), voice="xunanchuan_v3.1")
    if failed:
        with pytest.raises(RuntimeError):
            asyncio.run(call)
        assert not output.exists()
    else:
        asyncio.run(call)
        assert output.read_bytes() == b"test-mp3"
    runs = [event for event in requests if event["header"]["action"] == "run-task"]
    assert len(runs) == 1
    assert runs[0]["payload"]["model"] == "qwen-audio-3.1-tts-plus"
    assert runs[0]["payload"]["parameters"]["voice"] == "xunanchuan_v3.1"
