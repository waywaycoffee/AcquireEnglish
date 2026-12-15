"""Run the RAZ batch only while a shared Linux host has enough spare capacity.

Keep this supervisor free of application imports. It must be able to decline a
start before loading the API, Pillow or the catalog. systemd handles backoff.
"""
from __future__ import annotations

from pathlib import Path
import subprocess
import sys

TEMPORARY_FAILURE = 75


def pressure(*, starting: bool, proc: Path = Path("/proc")) -> str:
    try:
        available = next(int(line.split()[1]) for line in
                         (proc / "meminfo").read_text().splitlines()
                         if line.startswith("MemAvailable:"))
        if available < (768 if starting else 512) * 1024:
            return "memory_available"
        for resource, level, limit in (("memory", "some", 4), ("io", "full", 35)):
            # Linux PSI reports the percentage of stalled time over ten seconds.
            line = next(line for line in (proc / "pressure" / resource).read_text().splitlines()
                        if line.startswith(level + " "))
            avg = float(dict(item.split("=") for item in line.split()[1:])["avg10"])
            if avg >= limit:
                return resource + "_pressure"
    except (OSError, KeyError, StopIteration, IndexError, ValueError):
        return "metrics_unavailable"
    return ""


def run() -> int:
    reason = pressure(starting=True)
    if not reason:
        with subprocess.Popen([sys.executable, "-u", "-m", "app.services.tapbook_precompute",
                               "--run", "--prefix", "raz-", "--limit", "0", "--delay", "1"]) as child:
            while True:
                try:
                    return child.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    reason = pressure(starting=False)
                if reason:
                    child.terminate()
                    try:
                        child.wait(timeout=8)
                    except subprocess.TimeoutExpired:
                        child.kill()
                    break
    print("Batch deferred:", reason, flush=True)
    return TEMPORARY_FAILURE


if __name__ == "__main__":
    raise SystemExit(run())
