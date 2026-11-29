#!/usr/bin/env python3
"""Generate nce-player demo sentence MP3s on this GPU box and upload to ECS/OSS.

Uses Qwen3-TTS (tools/qwen3_tts) → reading TTS RPC upload (content-addressed
under media/reading/tts/) AND a stable demo key under media/reading/nce-demo/.

Never ships audio into the APK. Requires SSH host `acquireenglish` (or
READING_TTS_SSH) with ECS API checkout.

Usage:
  D:\\AcquireEnglish\\tools\\qwen3_tts\\.venv\\Scripts\\python.exe \\
    tools\\nce_flow\\generate_demo_audio.py
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAMPLE = Path(__file__).resolve().parent / "player" / "samples" / "demo-lesson.json"
QWEN_ROOT = ROOT / "tools" / "qwen3_tts"
SSH_HOST = os.environ.get("READING_TTS_SSH", "acquireenglish")
VOICE = (os.environ.get("NCE_DEMO_VOICE") or "longanfengyue").strip()


def rpc(payload: dict) -> dict | None:
    result = subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=15",
            SSH_HOST,
            "cd /opt/acquireenglish/services/api && "
            ".venv/bin/python -m app.services.reading_tts_rpc",
        ],
        input=json.dumps(payload),
        capture_output=True,
        timeout=300,
        check=False,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode:
        raise RuntimeError(
            f"ECS RPC failed: {result.stderr.strip() or result.stdout}"
        )
    raw = (result.stdout or "").strip()
    if not raw or raw == "null":
        return None
    data = json.loads(raw)
    if isinstance(data, dict) and data.get("error"):
        raise RuntimeError(str(data["error"]))
    return data if isinstance(data, dict) else None


def put_demo_media(rel: str, mp3: Path) -> dict:
    """Write under reading/{rel} via a one-shot ECS Python snippet."""
    b64 = base64.b64encode(mp3.read_bytes()).decode("ascii")
    py = (
        "import base64,json,sys\n"
        "from pathlib import Path\n"
        "from app.services import content_media as cm\n"
        "from app.services import oss_storage\n"
        f"rel={rel!r}\n"
        f"data=base64.b64decode({b64!r})\n"
        "path=cm.namespace_root('reading')/rel\n"
        "stored=oss_storage.persist_bytes(f'reading/{rel}', data, local_path=path, "
        "content_type='audio/mpeg')\n"
        "from app.services import content_media as cm2\n"
        "print(json.dumps({'relative': rel, 'audio_url': cm2.public_url('reading', rel), "
        "'bytes': len(data), 'stored': stored}, ensure_ascii=False))\n"
    )
    result = subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=15",
            SSH_HOST,
            "cd /opt/acquireenglish/services/api && .venv/bin/python -",
        ],
        input=py,
        capture_output=True,
        timeout=120,
        check=False,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode:
        raise RuntimeError(
            f"ECS put_demo_media failed: {result.stderr.strip() or result.stdout}"
        )
    raw = (result.stdout or "").strip().splitlines()[-1]
    return json.loads(raw)


def synthesize(text: str, out_mp3: Path) -> bool:
    if str(QWEN_ROOT) not in sys.path:
        sys.path.insert(0, str(QWEN_ROOT))
    from synthesize import synthesize_to_file  # type: ignore

    return bool(synthesize_to_file(text, out_mp3, voice=VOICE, language="en"))


def main() -> int:
    if not SAMPLE.is_file():
        print(f"missing sample: {SAMPLE}", file=sys.stderr)
        return 2
    data = json.loads(SAMPLE.read_text(encoding="utf-8"))
    lesson_id = str(data.get("lessonId") or "demo-nce-hello")
    sentences = data.get("sentences") or []
    if not isinstance(sentences, list) or not sentences:
        print("no sentences in demo sample", file=sys.stderr)
        return 2

    print(f"voice={VOICE} lesson={lesson_id} count={len(sentences)}")
    results = []
    with tempfile.TemporaryDirectory(prefix="nce-demo-") as folder:
        tmp = Path(folder)
        for i, row in enumerate(sentences):
            if not isinstance(row, dict):
                continue
            text = " ".join(str(row.get("en") or row.get("text") or "").split())
            if not text:
                continue
            sid = str(row.get("id") if row.get("id") is not None else i)
            mp3 = tmp / f"{sid}.mp3"
            print(f"[{sid}] synthesize: {text}")
            if not synthesize(text, mp3):
                print(f"[{sid}] synth failed", file=sys.stderr)
                return 1
            print(f"[{sid}] bytes={mp3.stat().st_size} upload TTS cache…")
            cached = rpc(
                {
                    "action": "upload",
                    "text": text,
                    "voice": VOICE,
                    "language": "en",
                    "mp3_b64": base64.b64encode(mp3.read_bytes()).decode("ascii"),
                }
            )
            demo_rel = f"nce-demo/{lesson_id}/{sid}.mp3"
            print(f"[{sid}] put demo key {demo_rel}…")
            demo = put_demo_media(demo_rel, mp3)
            results.append(
                {
                    "id": sid,
                    "en": text,
                    "tts_url": (cached or {}).get("audio_url"),
                    "demo_url": demo.get("audio_url"),
                    "relative": demo_rel,
                    "bytes": demo.get("bytes"),
                }
            )
            print(f"[{sid}] ok demo_url={str(demo.get('audio_url') or '')[:80]}…")

    print(json.dumps({"ok": True, "voice": VOICE, "items": results}, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
