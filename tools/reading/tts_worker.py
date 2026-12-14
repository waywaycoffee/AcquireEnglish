"""RTX 5060 Ti worker: claim reading TTS jobs from ECS and fill shared packs.

Flow mirrors tools/subtitle/gpu_worker.py:
  SSH RPC claim → batched Qwen3-TTS on 5060 Ti → upload_batch on ECS → complete.

Env:
  READING_TTS_PROVIDER    qwen3_local only (dashscope/CosyVoice forbidden)
  READING_TTS_SSH         default acquireenglish-ts (Tailscale); public
                          acquireenglish is fallback when TS is down
  READING_TTS_POLL        seconds between empty claims (default 5)
  READING_TTS_HB_EVERY    heartbeat every N sentences (default 5)
  READING_TTS_HB_SECONDS  or every N seconds, whichever first (default 60)
  QWEN3_TTS_BATCH         sentences per GPU generate call (default 8; 12 can OOM)
  READING_TTS_IDLE_EXITS  consecutive empty claims before exit and GPU release
                          (default 3; 0 keeps polling forever)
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
SYNTH_BATCH = max(1, int(os.environ.get("QWEN3_TTS_BATCH", "8")))
# Exit after this many empty claims so a finished queue drops the model.
# 0 keeps the old resident loop.
IDLE_EXITS = max(0, int(os.environ.get("READING_TTS_IDLE_EXITS", "3")))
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


def _qwen_root() -> Path | None:
    root = Path(__file__).resolve().parents[1] / "qwen3_tts"
    return root if root.is_dir() else None


def synthesize_batch_local(texts: list[str], voice: str, out_dir: Path) -> list[Path]:
    if TTS_PROVIDER != "qwen3_local":
        raise RuntimeError("only qwen3_local supports batch synth")
    qwen_root = _qwen_root()
    if qwen_root is None:
        raise RuntimeError("qwen3_local: missing tools/qwen3_tts")
    if str(qwen_root) not in sys.path:
        sys.path.insert(0, str(qwen_root))
    from synthesize import synthesize_batch_to_mp3s  # type: ignore

    return synthesize_batch_to_mp3s(texts, out_dir, voice=voice, language="en")


def _chunks(items: list, size: int):
    for i in range(0, len(items), size):
        yield items[i : i + size]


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
        pending: list[tuple[int, str]] = []
        for i, item in enumerate(sentences):
            if not isinstance(item, dict):
                continue
            text = " ".join(str(item.get("text") or "").split())
            if not text:
                continue
            if item.get("ready") and item.get("audio_url"):
                continue
            pending.append((i, text))

        last_hb_at = time.monotonic()
        for batch in _chunks(pending, SYNTH_BATCH):
            idxs = [i for i, _ in batch]
            texts = [t for _, t in batch]
            with tempfile.TemporaryDirectory(prefix="reading-tts-") as folder:
                ts = time.monotonic()
                mp3_paths = synthesize_batch_local(texts, voice, Path(folder))
                synth_s += time.monotonic() - ts
                n_synth += len(texts)
                if len(mp3_paths) != len(texts):
                    raise RuntimeError(
                        f"batch size mismatch synth={len(mp3_paths)} texts={len(texts)}"
                    )
                # Read bytes before tempdir cleanup.
                items = [
                    {
                        "text": text,
                        "voice": voice,
                        "language": "en",
                        "mp3_b64": base64.b64encode(mp3.read_bytes()).decode("ascii"),
                    }
                    for text, mp3 in zip(texts, mp3_paths)
                ]

            uploaded = None
            tu = time.monotonic()
            try:
                uploaded = rpc({"action": "upload_batch", "items": items})
            except RuntimeError as exc:
                if "upload_batch" not in str(exc) and "unknown action" not in str(exc).lower():
                    raise
                uploaded = None
            upload_s += time.monotonic() - tu
            results = (uploaded or {}).get("items") if isinstance(uploaded, dict) else None
            if not isinstance(results, list) or len(results) != len(texts):
                # Older ECS without upload_batch: fall back to per-sentence upload.
                results = []
                tu = time.monotonic()
                for it in items:
                    one = rpc(
                        {
                            "action": "upload",
                            "text": it["text"],
                            "voice": voice,
                            "language": "en",
                            "mp3_b64": it["mp3_b64"],
                        }
                    )
                    if not one:
                        raise RuntimeError("upload failed after batch synth")
                    results.append(one)
                upload_s += time.monotonic() - tu
            for i, text, saved in zip(idxs, texts, results):
                if not isinstance(saved, dict) or not saved.get("audio_url"):
                    raise RuntimeError(f"synthesize/upload failed for sentence {i}")
                sentences[i] = {
                    "text": text,
                    "hash": saved.get("hash"),
                    "audio_url": saved.get("audio_url"),
                    "ready": True,
                }
            now = time.monotonic()
            if now - last_hb_at >= HB_SECONDS or len(batch) >= HB_EVERY:
                rpc(
                    {
                        "action": "heartbeat",
                        "job": {"id": job_id, "lease": lease},
                        "state": "working",
                    }
                )
                last_hb_at = now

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
            f"n={len(sentences)} synth={n_synth} batch={SYNTH_BATCH} "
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


def release_gpu() -> None:
    qwen_root = _qwen_root()
    if qwen_root is not None and str(qwen_root) not in sys.path:
        sys.path.insert(0, str(qwen_root))
    try:
        from synthesize import release_model  # type: ignore

        release_model()
    except Exception as exc:  # noqa: BLE001
        print(f"release model: {exc}", file=sys.stderr, flush=True)
    import gc

    gc.collect()


def loop_forever() -> None:
    print(
        f"reading TTS worker started provider={TTS_PROVIDER} ssh={SSH_HOST} "
        f"batch={SYNTH_BATCH} hb_every={HB_EVERY}/{HB_SECONDS:.0f}s "
        f"lease={LEASE_SECONDS:.0f}s idle_exits={IDLE_EXITS} "
        f"(5060 Ti → ECS packs)",
        flush=True,
    )
    idle = 0
    while True:
        try:
            job = rpc({"action": "claim", "lease_seconds": LEASE_SECONDS})
            if job is None:
                idle += 1
                if IDLE_EXITS and idle >= IDLE_EXITS:
                    print(
                        f"queue idle x{idle}, releasing GPU and exiting",
                        flush=True,
                    )
                    release_gpu()
                    return
                time.sleep(POLL)
                continue
            idle = 0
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
