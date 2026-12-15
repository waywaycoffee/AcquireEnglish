"""Run a previously installed instrumented prod build and save a private report."""
import argparse
import csv
import json
import os
from pathlib import Path
import re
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
    fields = "path status passes scroll budgetUs frames activeFps p95Us interval95Us slow longGaps".split()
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
    args = parser.parse_args()
    verify(args.version)
    if not (Path.home()/".acquireenglish-perf-device.lock").exists():
        raise RuntimeError("Reserve the performance device first")
    dest = args.destination
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        raise RuntimeError("Choose a new file for this run")
    adb("am", "force-stop", PKG)
    adb(f"rm -f {BASE}sweep.jsonl; : > {BASE}sweep.request")
    adb("am", "start", "-n", PKG+"/.MainActivity")
    try:
        for i in range(72):
            time.sleep(10)
            raw = adb(f"if test -f {BASE}sweep.jsonl; then cat {BASE}sweep.jsonl; fi")
            if not raw:
                if i >= 3:
                    raise RuntimeError("No telemetry from app")
                continue
            dest.write_text(raw)
            print(len(raw.splitlines()), flush=True)
            if json.loads(raw.splitlines()[-1]).get("finished"):
                break
        else:
            raise TimeoutError("Sweep incomplete")
        verify(args.version)
        report(raw, dest)
    finally:
        adb("rm", "-f", BASE+"sweep.request")
