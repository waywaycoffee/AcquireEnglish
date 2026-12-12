"""ECS-side RPC for the 5060 Ti reading TTS worker (JSON over SSH stdin)."""
from __future__ import annotations

import asyncio
import json
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

from app.config import settings
from app.services import reading_speech_cache as rsc
from app.services import reading_tts_queue as rtq
from app.services.reading_aliyun import QwenAudioTts


async def run(command: dict) -> dict | None:
    action = command.get("action")
    if action == "claim":
        job = rtq.claim(lease_seconds=float(command.get("lease_seconds") or 600))
        return job
    job = command.get("job") or {}
    job_id = str(job.get("id") or "")
    lease = str(job.get("lease") or command.get("lease") or "")
    if action == "heartbeat":
        ok = rtq.heartbeat(job_id, lease, state=str(command.get("state") or "working"))
        return {"ok": ok}
    if action == "fail":
        return rtq.fail(job_id, lease, str(command.get("error") or "worker failed"))
    if action == "complete":
        payload = command.get("payload") or {}
        return rtq.complete(job_id, lease, payload=payload)
    if action == "synthesize":
        # Optional: synth on ECS with DashScope when the GPU box has no key.
        text = rsc.normalize_speech_text(str(command.get("text") or ""))
        voice = str(command.get("voice") or "longanfengyue")
        language = str(command.get("language") or "en")
        if not text:
            raise RuntimeError("empty text")
        hit = rsc.lookup_url(text=text, voice=voice, language=language)
        if hit is not None:
            return hit
        from app.services.compute_routing import cloud_tts_rpc_allowed

        if not cloud_tts_rpc_allowed():
            raise RuntimeError(
                "cloud_tts_disabled: use 5060 Ti TTS worker, or flip admin "
                "「算力链路」to 全走云端 / tts_batch=dashscope "
                "(legacy env READING_ALLOW_CLOUD_TTS=1 only applies before first save)"
            )
        if not (settings.dashscope_api_key or "").strip():
            raise RuntimeError("DASHSCOPE_API_KEY missing on ECS")
        tmp_path: str | None = None
        try:
            with NamedTemporaryFile(suffix=".mp3", delete=False) as tmp:
                tmp_path = tmp.name
            await QwenAudioTts(settings.dashscope_api_key).synthesize(
                text,
                tmp_path,
                voice=voice,
                language=language,
            )
            data = Path(tmp_path).read_bytes()
            return rsc.save_bytes(data, text=text, voice=voice, language=language)
        finally:
            if tmp_path:
                Path(tmp_path).unlink(missing_ok=True)
    if action == "upload":
        text = rsc.normalize_speech_text(str(command.get("text") or ""))
        voice = str(command.get("voice") or "longanfengyue")
        language = str(command.get("language") or "en")
        b64 = command.get("mp3_b64")
        if not text or not isinstance(b64, str) or not b64:
            raise RuntimeError("text + mp3_b64 required")
        import base64

        data = base64.b64decode(b64)
        return rsc.save_bytes(data, text=text, voice=voice, language=language)
    if action == "upload_batch":
        # One SSH round-trip for a page chunk (paired with batched GPU synth).
        import base64

        raw_items = command.get("items")
        if not isinstance(raw_items, list) or not raw_items:
            raise RuntimeError("items required")
        if len(raw_items) > 32:
            raise RuntimeError("upload_batch capped at 32 items")
        out: list[dict] = []
        for raw in raw_items:
            if not isinstance(raw, dict):
                raise RuntimeError("invalid upload_batch item")
            text = rsc.normalize_speech_text(str(raw.get("text") or ""))
            voice = str(raw.get("voice") or "longanfengyue")
            language = str(raw.get("language") or "en")
            b64 = raw.get("mp3_b64")
            if not text or not isinstance(b64, str) or not b64:
                raise RuntimeError("text + mp3_b64 required in batch item")
            data = base64.b64decode(b64)
            out.append(rsc.save_bytes(data, text=text, voice=voice, language=language))
        return {"items": out}
    raise RuntimeError(f"unknown action: {action}")


def main() -> None:
    command = json.load(sys.stdin)
    result = asyncio.run(run(command))
    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
