#!/usr/bin/env python3
"""ECS-side reading TTS drain: claim jobs and synthesize with DashScope.

Mirrors tools/reading/tts_worker.py but calls app.services.reading_tts_rpc.run()
in-process (no SSH hop), so it runs on the ECS box with tts_batch=dashscope.

Usage:
  cd /opt/acquireenglish/services/api
  PYTHONPATH=. .venv/bin/python /opt/acquireenglish/tools/reading/ecs_tts_runner.py \
      --threads 6 --log /var/log/ae-tts-runner.log
"""
from __future__ import annotations

import argparse
import asyncio
import json
import sys
import time
from pathlib import Path

API_DIR = Path("/opt/acquireenglish/services/api")
sys.path.insert(0, str(API_DIR))

from app.services import reading_tts_queue as rtq  # noqa: E402
from app.services.reading_tts_rpc import run as rpc_run  # noqa: E402


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


async def fill_job(job: dict, sem: asyncio.Semaphore) -> None:
    job_id = job["id"]
    lease = job["lease"]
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
            saved = None
            last_exc: Exception | None = None
            for attempt in range(1, 5):
                async with sem:
                    try:
                        saved = await rpc_run(
                            {"action": "synthesize", "text": text,
                             "voice": voice, "language": "en"}
                        )
                        break
                    except Exception as exc:  # noqa: BLE001
                        last_exc = exc
                        msg = str(exc)
                        log(f"synth err job={job_id} s={i} try{attempt}: {msg[:160]}")
                        if "rate limit" in msg.lower() or "throttl" in msg.lower():
                            await asyncio.sleep(2 * attempt)
                            continue
                        raise
            if saved is None:
                raise RuntimeError(str(last_exc) if last_exc else "synthesize empty")
            if not saved or not saved.get("audio_url"):
                raise RuntimeError(f"synthesize failed for sentence {i}")
            sentences[i] = {
                "text": text,
                "hash": saved.get("hash"),
                "audio_url": saved.get("audio_url"),
                "ready": True,
            }
            await rpc_run({"action": "heartbeat",
                           "job": {"id": job_id, "lease": lease},
                           "state": "working"})
        await rpc_run({"action": "complete",
                       "job": {"id": job_id, "lease": lease},
                       "payload": {"sentences": sentences}})
        log(f"done {job_id} doc={job.get('doc_id')} p={job.get('page_index')} "
            f"voice={voice} n={len(sentences)}")
    except Exception as exc:  # noqa: BLE001
        log(f"fail {job_id} doc={job.get('doc_id')} p={job.get('page_index')}: {exc}")
        try:
            await rpc_run({"action": "fail",
                           "job": {"id": job_id, "lease": lease},
                           "error": str(exc)[:500]})
        except Exception:  # noqa: BLE001
            pass


async def worker_loop(name: int, sem: asyncio.Semaphore, counter: list[int],
                      stop_after: int | None) -> None:
    while True:
        if stop_after is not None and counter[0] >= stop_after:
            return
        try:
            job = rtq.claim(lease_seconds=1800)
        except Exception as exc:  # noqa: BLE001
            log(f"claim err: {exc}")
            await asyncio.sleep(5)
            continue
        if job is None:
            log(f"w{name} queue empty, idle")
            await asyncio.sleep(10)
            if stop_after is not None:
                return
            continue
        await fill_job(job, sem)
        counter[0] += 1


async def main_async(args: argparse.Namespace) -> None:
    sem = asyncio.Semaphore(args.concurrency)
    counter = [0]
    log(f"runner start threads={args.threads} concurrency={args.concurrency}")
    await asyncio.gather(*[
        worker_loop(i, sem, counter, args.limit) for i in range(args.threads)
    ])
    log(f"runner exit, processed={counter[0]}")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--threads", type=int, default=4)
    p.add_argument("--concurrency", type=int, default=6)
    p.add_argument("--limit", type=int, default=None, help="stop after N jobs")
    args = p.parse_args()
    asyncio.run(main_async(args))


if __name__ == "__main__":
    main()
