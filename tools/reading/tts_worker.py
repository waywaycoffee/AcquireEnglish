"""RTX 5060 Ti worker: claim reading TTS jobs from ECS and fill shared packs.

Flow mirrors tools/subtitle/gpu_worker.py:
  SSH RPC claim → synthesize each sentence (Qwen3-TTS on 5060 Ti) →
  upload/cache on ECS → complete → shared + personal packs.

Env:
  READING_TTS_PROVIDER    qwen3_local only (dashscope/CosyVoice forbidden)
  READING_TTS_SSH         default acquireenglish-ts (Tailscale); public
                          acquireenglish is fallback when TS is down
  READING_TTS_POLL        seconds between empty claims (default 5)
  READING_TTS_HB_EVERY    heartbeat every N sentences (default 5)
  READING_TTS_HB_SECONDS  or every N seconds, whichever first (default 60)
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

# Prefer Tailscale; public ECS SSH is the historical bottleneck (banner/retry storms).
SSH_HOST = (os.environ.get("READING_TTS_SSH") or "acquireenglish-ts").strip() or "acquireenglish-ts"
POLL = float(os.environ.get("READING_TTS_POLL", "5"))
HB_EVERY = max(1, int(os.environ.get("READING_TTS_HB_EVERY", "5")))
HB_SECONDS = max(15.0, float(os.environ.get("READING_TTS_HB_SECONDS", "60")))
LEASE_SECONDS = float(os.environ.get("READING_TTS_LEASE_SECONDS", "1800"))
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
    "getsockname failed",
    "not a socket",
)

def _is_ssh_transient(message: str) -> bool:
    low = (message or "").lower()
    return any(needle in low for needle in _SSH_TRANSIENT)


def _ssh_base_args() -> list[str]:
    """SSH flags for ECS RPC.

    Do not enable ControlMaster here: OpenSSH_for_Windows ControlPath sockets
    fail with ``getsockname failed: Not a socket``. Tailscale + fewer
    heartbeats is the Windows-safe speedup.
    """
    return [
        "ssh",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=12",
        "-o",
        "ConnectionAttempts=2",
        "-o",
        "TCPKeepAlive=yes",
        "-o",
        "ServerAliveInterval=15",
        "-o",
        "ServerAliveCountMax=4",
        "-o",
        "ControlMaster=no",
    ]


def rpc(payload: dict) -> dict | None:
    timeout = 900 if payload.get("action") in ("synthesize", "complete", "upload") else 120
    # Multiplexed TS path rarely needs deep retries; keep a few for upload/complete.
    max_attempts = 5 if payload.get("action") in ("upload", "complete", "heartbeat") else 3
    last_err = ""
    for attempt in range(1, max_attempts + 1):
        result = subprocess.run(
            [
                *_ssh_base_args(),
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
        wait = min(15.0, 1.5 * attempt)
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
    # CosyVoice / dashscope path intentionally dead — never call cloud TTS.
    return False


def _maybe_heartbeat(
    *,
    job_id: str,
    lease: str,
    sentence_i: int,
    last_hb_at: float,
    last_hb_i: int,
    force: bool = False,
) -> tuple[float, int]:
    now = time.monotonic()
    due = force or (sentence_i - last_hb_i >= HB_EVERY) or (now - last_hb_at >= HB_SECONDS)
    if not due:
        return last_hb_at, last_hb_i
    rpc(
        {
            "action": "heartbeat",
            "job": {"id": job_id, "lease": lease},
            "state": "working",
        }
    )
    return now, sentence_i


def fill_job(job: dict) -> None:
    job_id = job["id"]
    lease = job.get("lease") or ""
    # Voice id comes from the job. Book pregen queues
    # longanfengyue (emotional female) + longze_v3.1 (emotional male).
    voice = job.get("voice") or "longanfengyue"
    payload = job.get("payload") or {}
    sentences = list(payload.get("sentences") or [])
    t0 = time.monotonic()
    synth_s = 0.0
    upload_s = 0.0
    n_synth = 0
    try:
        last_hb_at = time.monotonic()
        last_hb_i = -1
        for i, item in enumerate(sentences):
            if not isinstance(item, dict):
                continue
            text = " ".join(str(item.get("text") or "").split())
            if not text:
                continue
            if item.get("ready") and item.get("audio_url"):
                continue
            saved = None
            with tempfile.TemporaryDirectory(prefix="reading-tts-") as folder:
                mp3 = Path(folder) / "out.mp3"
                ts = time.monotonic()
                if synthesize_local(text, voice, mp3):
                    synth_s += time.monotonic() - ts
                    n_synth += 1
                    tu = time.monotonic()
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
                    upload_s += time.monotonic() - tu
            if not saved:
                # Cloud synthesize RPC is banned; do not call it.
                raise RuntimeError(f"synthesize failed for sentence {i}")
            sentences[i] = {
                "text": text,
                "hash": saved.get("hash"),
                "audio_url": saved.get("audio_url"),
                "ready": True,
            }
            last_hb_at, last_hb_i = _maybe_heartbeat(
                job_id=job_id,
                lease=lease,
                sentence_i=i,
                last_hb_at=last_hb_at,
                last_hb_i=last_hb_i,
            )
        rpc(
            {
                "action": "complete",
                "job": {"id": job_id, "lease": lease},
                "payload": {"sentences": sentences},
            }
        )
        elapsed = time.monotonic() - t0
        print(
            f"done {job_id} doc={job.get('doc_id')} page={job.get('page_index')} "
            f"n={len(sentences)} synth={n_synth} "
            f"synth_s={synth_s:.1f} upload_s={upload_s:.1f} total_s={elapsed:.1f} "
            f"ssh={SSH_HOST}",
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
        f"reading TTS worker started provider={TTS_PROVIDER} ssh={SSH_HOST} "
        f"hb_every={HB_EVERY}/{HB_SECONDS:.0f}s lease={LEASE_SECONDS:.0f}s "
        f"(5060 Ti → ECS packs)",
        flush=True,
    )
    while True:
        try:
            job = rpc({"action": "claim", "lease_seconds": LEASE_SECONDS})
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
        job = rpc({"action": "claim", "lease_seconds": LEASE_SECONDS})
        if job is None:
            print("no jobs", flush=True)
            return
        fill_job(job)
        return
    loop_forever()


if __name__ == "__main__":
    main()
