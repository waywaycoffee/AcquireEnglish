# -*- coding: utf-8 -*-
"""Watchdog: keep local_llm_runner alive until batches finish; restart on crash."""
from __future__ import annotations

import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)  # docs/ai漫剧
REPO = os.path.dirname(os.path.dirname(ROOT))
RUNNER = os.path.join(ROOT, "local_llm_runner.py")
LOG = os.path.join(HERE, "runner_remaining.log")
PID_FILE = os.path.join(HERE, "runner_keep.pid.txt")

BASE = os.environ.get("AE_LLM_BASE", "http://127.0.0.1:8080/v1")
MODEL = os.environ.get("AE_LLM_MODEL", "Qwen3.6-27B-Q4_K_M.gguf")
KEY = os.environ.get("AE_LLM_KEY", "local")
BATCH_START = os.environ.get("AE_BATCH_START", "4")
BATCH_END = os.environ.get("AE_BATCH_END", "72")
# 护卡：章/书冷却 + 略降 max_tokens，避免 GPU 长时间满载
PAUSE_SEC = os.environ.get("AE_PAUSE_SEC", "20")
PAUSE_BOOK_SEC = os.environ.get("AE_PAUSE_BOOK_SEC", "60")
MAX_TOKENS = os.environ.get("AE_MAX_TOKENS", "2800")


def log(msg: str) -> None:
    line = time.strftime("%Y-%m-%d %H:%M:%S") + " KEEP " + msg
    print(line, flush=True)
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(line + "\n")


def llm_ok() -> bool:
    try:
        with urllib.request.urlopen(BASE.rstrip("/") + "/models", timeout=8) as r:
            return 200 <= r.status < 300
    except Exception:
        return False


def main() -> int:
    with open(PID_FILE, "w", encoding="utf-8") as f:
        f.write(
            f"keep_pid={os.getpid()}\nbase={BASE}\nmodel={MODEL}\n"
            f"batches={BATCH_START}..{BATCH_END}\n"
        )
    log(f"watchdog start pid={os.getpid()} base={BASE} model={MODEL} "
        f"batches={BATCH_START}..{BATCH_END}")

    while True:
        while not llm_ok():
            log(f"waiting for LLM at {BASE} ...")
            time.sleep(20)
        log(f"LLM ok; launching runner batches={BATCH_START}..{BATCH_END}")
        cmd = [
            sys.executable,
            RUNNER,
            "--batch", str(BATCH_START),
            "--batch-end", str(BATCH_END),
            "--base-url", BASE,
            "--model", MODEL,
            "--api-key", KEY,
            "--max-tokens", str(MAX_TOKENS),
            "--max-retry", "2",
            "--pause-sec", str(PAUSE_SEC),
            "--pause-book-sec", str(PAUSE_BOOK_SEC),
        ]
        env = os.environ.copy()
        env["PYTHONUNBUFFERED"] = "1"
        with open(LOG, "a", encoding="utf-8") as out:
            out.write(time.strftime("%Y-%m-%d %H:%M:%S")
                      + " KEEP exec: " + " ".join(cmd) + "\n")
            out.flush()
            proc = subprocess.Popen(
                cmd,
                cwd=REPO,
                stdout=out,
                stderr=subprocess.STDOUT,
                env=env,
            )
            with open(PID_FILE, "a", encoding="utf-8") as pf:
                pf.write(f"runner_pid={proc.pid}\n")
            log(f"runner pid={proc.pid}")
            rc = proc.wait()
        log(f"runner exited rc={rc}; restart in 15s")
        # If clean finish (batches done), stop watchdog.
        if rc == 0:
            log("runner finished cleanly; watchdog exit")
            return 0
        time.sleep(15)


if __name__ == "__main__":
    raise SystemExit(main())
