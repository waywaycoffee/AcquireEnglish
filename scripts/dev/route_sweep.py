"""Run a previously installed instrumented prod build and save a private report."""
import argparse
import csv
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import time

BASE = "/sdcard/Android/data/com.acquire.english/files/"
PKG = "com.acquire.english"


def adb(*args):
    return subprocess.check_output(["adb", "-s", os.environ["ADB_SERIAL"], "shell", *args],
                                   timeout=60, text=True).strip()


def verify(code):
    package = adb("dumpsys", "package", PKG)
    if not re.search(rf"versionCode={code}\b", package):
        raise RuntimeError("Device version changed")
    if adb("getprop", "ro.serialno") != "b1481470":
        raise RuntimeError("Unexpected device")


def report(raw, dest):
    header, *entries = map(json.loads, raw.splitlines())
    results = {r["path"]: r for r in entries if "path" in r}
    fields = "path status passes scroll budgetUs frames activeFps p95Us interval95Us slow longGaps buildSlow rasterSlow".split()
    with dest.with_suffix(".csv").open("w", encoding="utf-8-sig") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        for path in header["inventory"]:
            writer.writerow(results.get(path, dict(path=path, status="unmeasured")))
    lib = Path(__file__).resolve().parents[2] / "apps/mobile/lib"
    with dest.with_suffix(".push.csv").open("w", encoding="utf-8-sig") as f:
        writer = csv.writer(f)
        writer.writerow(["文件", "行号", "导航方式", "状态"])
        for file in sorted(lib.rglob("*.dart")):
            for n, line in enumerate(file.read_text().splitlines(), 1):
                if line.strip().startswith("//"):
                    continue
                match = re.search(r"\b(MaterialPageRoute|CupertinoPageRoute|PageRouteBuilder)\s*(?:<[^;]*?>)?\s*\(", line)
                if match:
                    writer.writerow([str(file.relative_to(lib)), n, match[1], "需单独验证"])
    print(len(results), "/", len(header["inventory"]), "attempted")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("version", type=int)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--only", action="append", default=[], help="Repeat to select exact route templates")
    args = parser.parse_args()
    if any(not re.fullmatch(r"(?:/|push/)[A-Za-z0-9_:/.-]+", name) for name in args.only):
        parser.error("invalid route template")
    verify(args.version)
    if not (Path.home()/".acquireenglish-perf-device.lock").exists():
        raise RuntimeError("Reserve the performance device first")
    dest = args.destination
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        raise RuntimeError("Choose a new file for this run")
    adb("am", "force-stop", PKG)
    selection = shlex.quote("\n".join(args.only))
    adb(f"rm -f {BASE}sweep.jsonl; printf '%b' {selection} > {BASE}sweep.request")
    adb("am", "start", "-n", PKG+"/.MainActivity")
    try:
        for i in range(72):
            time.sleep(10)
            try:
                raw = adb(f"if test -f {BASE}sweep.jsonl; then cat {BASE}sweep.jsonl; fi")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                # Telemetry is stored on the phone. Resume pulling it after a Wi-Fi interruption.
                continue
            if not raw:
                if i >= 3:
                    raise RuntimeError("No telemetry from app")
                continue
            try:
                last = json.loads(raw.splitlines()[-1])
            except json.JSONDecodeError:
                continue
            dest.write_text(raw + "\n")
            print(len(raw.splitlines()), flush=True)
            if "finished" in last:
                break
        else:
            raise TimeoutError("Sweep incomplete")
        verify(args.version)
        report(raw, dest)
        if not last["finished"]:
            raise RuntimeError("Application left foreground. Partial report saved.")
    finally:
        adb("rm", "-f", BASE+"sweep.request")
