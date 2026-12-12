"""RTX 5060 Ti worker: claim reading TTS jobs from ECS and fill shared packs.

Flow mirrors tools/subtitle/gpu_worker.py:
  SSH RPC claim → synthesize each sentence (Qwen3-TTS on 5060 Ti by default, or
  DashScope CosyVoice when READING_TTS_PROVIDER=dashscope) → upload/cache on
  ECS → complete → shared + personal packs.

Env:
  READING_TTS_PROVIDER    qwen3_local (default) | dashscope (DashScope CosyVoice)
  DASHSCOPE_API_KEY       only when provider=dashscope; optional local key
  READING_TTS_SSH         default acquireenglish
  READING_TTS_POLL        seconds between empty claims (default 5)
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SSH_HOST = os.environ.get("READING_TTS_SSH", "acquireenglish")
POLL = float(os.environ.get("READING_TTS_POLL", "5"))
TTS_PROVIDER = (os.environ.get("READING_TTS_PROVIDER") or "qwen3_local").strip().lower()
if TTS_PROVIDER in {"dashscope", "cosyvoice", "cosy"}:
    raise SystemExit(
        "cosyvoice_forbidden: READING_TTS_PROVIDER=dashscope/CosyVoice is disabled. "
        "Use qwen3_local on RTX 5060 Ti."
    )


_SSH_TRANSIENT = (
    "connection closed",
    "closed by remote",
    "closed by",
    "connection reset",
    "broken pipe",
    "timed out",
    "connection timed out",
    "banner exchange",
    "not responding",
    "kex_exchange",
    "connection refused",
    "unknown error",
)


def _is_ssh_transient(message: str) -> bool:
    low = (message or "").lower()
    return any(needle in low for needle in _SSH_TRANSIENT)


def rpc(payload: dict) -> dict | None:
    timeout = 900 if payload.get("action") in ("synthesize", "complete", "upload") else 120
    # Public ECS SSH drops often; upload/complete must outlast flaky banner exchange.
    max_attempts = 8 if payload.get("action") in ("upload", "complete", "heartbeat") else 5
    last_err = ""
    for attempt in range(1, max_attempts + 1):
        result = subprocess.run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                "-o",
                "ConnectTimeout=25",
                "-o",
                "ConnectionAttempts=3",
                "-o",
                "TCPKeepAlive=yes",
                "-o",
                "ServerAliveInterval=10",
                "-o",
                "ServerAliveCountMax=6",
                SSH_HOST,
                "cd /opt/acquireenglish/services/api && "
                ".venv/bin/python -m app.services.reading_tts_rpc",
            ],
            input=json.dumps(payload),
            capture_output=True,
            timeout=timeout,
            check=False,
            encoding="utf-8",
            errors="replace",
        )
        if result.returncode == 0:
            raw = (result.stdout or "").strip()
            if not raw or raw == "null":
                return None
            data = json.loads(raw)
            if isinstance(data, dict) and data.get("error"):
                # Claimed jobs include prior attempt `error` text — not an RPC failure.
                if data.get("id") and data.get("lease") is not None:
                    return data
                raise RuntimeError(str(data["error"]))
            return data
        last_err = (result.stderr or result.stdout or "").strip()
        if not _is_ssh_transient(last_err) or attempt >= max_attempts:
            break
        wait = min(30.0, 2.0 * attempt)
        print(
            f"rpc retry {attempt}/{max_attempts} after SSH glitch: {last_err[:160]}",
            file=sys.stderr,
            flush=True,
        )
        time.sleep(wait)
    raise RuntimeError(f"ECS reading TTS RPC failed: {last_err}")


def synthesize_qwen3_local(text: str, voice: str, out_path: Path) -> bool:
    if TTS_PROVIDER != "qwen3_local":
        return False
    qwen_root = Path(__file__).resolve().parents[1] / "qwen3_tts"
    if not qwen_root.is_dir():
        print("qwen3_local: missing tools/qwen3_tts", file=sys.stderr)
        return False
    try:
        if str(qwen_root) not in sys.path:
            sys.path.insert(0, str(qwen_root))
        from synthesize import synthesize_to_file  # type: ignore

        return synthesize_to_file(
            text, out_path, voice=voice, language="en"
        )
    except Exception as exc:  # noqa: BLE001
        print(f"qwen3_local synth failed: {exc}", file=sys.stderr)
        return False


def synthesize_local(text: str, voice: str, out_path: Path) -> bool:
    if TTS_PROVIDER == "qwen3_local":
        return synthesize_qwen3_local(text, voice, out_path)
    key = (os.environ.get("DASHSCOPE_API_KEY") or "").strip().lstrip("\ufeff")
    key = key.strip('"').strip("'")
    if not key:
        return False
    os.environ["DASHSCOPE_API_KEY"] = key
    # Reuse ECS adapter code if checked out locally; else fall back to RPC.
    try:
        sys.path.insert(
            0,
            str(Path(__file__).resolve().parents[2] / "services" / "api"),
        )
        from app.services.reading_aliyun import QwenAudioTts  # type: ignore

        import asyncio

        asyncio.run(
            QwenAudioTts(key).synthesize(text, str(out_path), voice=voice, language="en")
        )
        return out_path.is_file() and out_path.stat().st_size > 64
    except Exception as exc:  # noqa: BLE001
        print(f"local synth failed, will use ECS: {exc}", file=sys.stderr)
        return False


def fill_job(job: dict) -> None:
    job_id = job["id"]
    lease = job.get("lease") or ""
    # Voice id comes from the job (Aliyun CosyVoice). Book pregen queues
    # longanfengyue (emotional female) + longze_v3.1 (emotional male).
    voice = job.get("voice") or "longanfengyue"
    payload = job.get("payload") or {}
    sentences = list(payload.get("sentences") or [])
    try:
        for i, item in enumerate(sentences):
            if not isinstance(item, dict):
                continue
            text = " ".join(str(item.get("text") or "").split())
            if not text:
                continue
            if item.get("ready") and item.get("audio_url"):
                continue
            # Default: Qwen3-TTS (longanfengyue→Serena, longze_v3.1→Ryan). DashScope
            # when READING_TTS_PROVIDER=dashscope. ECS RPC fallback needs
            # READING_ALLOW_CLOUD_TTS=1. Always upload/cache onto ECS packs.
            saved = None
            with tempfile.TemporaryDirectory(prefix="reading-tts-") as folder:
                mp3 = Path(folder) / "out.mp3"
                if synthesize_local(text, voice, mp3):
                    saved = rpc(
                        {
                            "action": "upload",
                            "text": text,
                            "voice": voice,
                            "language": "en",
                            "mp3_b64": base64.b64encode(mp3.read_bytes()).decode(
                                "ascii"
                            ),
                        }
                    )
            if not saved:
                try:
                    saved = rpc(
                        {
                            "action": "synthesize",
                            "text": text,
                            "voice": voice,
                            "language": "en",
                        }
                    )
                except RuntimeError as exc:
                    if "cloud_tts_disabled" not in str(exc):
                        raise
                    saved = None
            if not saved:
                raise RuntimeError(f"synthesize failed for sentence {i}")
            sentences[i] = {
                "text": text,
                "hash": saved.get("hash"),
                "audio_url": saved.get("audio_url"),
                "ready": True,
            }
            rpc(
                {
                    "action": "heartbeat",
                    "job": {"id": job_id, "lease": lease},
                    "state": "working",
                }
            )
        rpc(
            {
                "action": "complete",
                "job": {"id": job_id, "lease": lease},
                "payload": {"sentences": sentences},
            }
        )
        print(
            f"done {job_id} doc={job.get('doc_id')} page={job.get('page_index')} "
            f"n={len(sentences)}",
            flush=True,
        )
    except Exception as exc:  # noqa: BLE001
        print(f"fail {job_id}: {exc}", file=sys.stderr, flush=True)
        # Always try to release the lease. fail() requeues when attempts < 5.
        # SSH blips often cannot reach fail RPC — lease then expires via
        # requeue_stale_working on the next claim cycle.
        try:
            rpc(
                {
                    "action": "fail",
                    "job": {"id": job_id, "lease": lease},
                    "error": str(exc)[:500],
                }
            )
        except Exception:  # noqa: BLE001
            pass


def loop_forever() -> None:
    print(
        f"reading TTS worker started provider={TTS_PROVIDER} (5060 Ti → ECS packs)",
        flush=True,
    )
    while True:
        try:
            job = rpc({"action": "claim", "lease_seconds": 600})
            if job is None:
                time.sleep(POLL)
                continue
            fill_job(job)
        except Exception as exc:  # noqa: BLE001
            print(f"worker loop error: {exc}", file=sys.stderr, flush=True)
            time.sleep(POLL)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--once",
        action="store_true",
        help="Claim and process at most one job then exit",
    )
    args = parser.parse_args()
    if args.once:
        job = rpc({"action": "claim", "lease_seconds": 600})
        if job is None:
            print("no jobs", flush=True)
            return
        fill_job(job)
        return
    loop_forever()


if __name__ == "__main__":
    main()
