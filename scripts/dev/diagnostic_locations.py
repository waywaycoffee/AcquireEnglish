"""Resolve release stack locations from a downloaded private diagnostic report."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--addr2line", default=shutil.which("llvm-addr2line"))
    args = parser.parse_args()
    data = json.loads(args.report.read_text(encoding="utf-8"))
    version = data["version"]
    if not re.fullmatch(r"\d+\.\d+\.\d+\+\d+", version):
        parser.error("Invalid report version")
    locations = dict.fromkeys(
        loc for event in data["events"] for loc in event.get("stack", [])
    )
    addresses = []
    for loc in locations:
        if re.fullmatch(r"virt [0-9a-fA-F]{4,16}", loc):
            addresses.append("0x" + loc[5:])
        elif re.fullmatch(r"[a-zA-Z_0-9./-]+\.dart:\d+:\d+", loc):
            print(loc)
    if not addresses:
        if not locations:
            parser.error("No stack locations in this report")
        return
    symbols = (
        Path.home()
        / ".acquireenglish-symbols/android"
        / version
        / "app.android-arm64.symbols"
    )
    if not symbols.is_file():
        parser.error(f"Missing matching build symbols: {symbols}")
    tool = args.addr2line
    if not tool:
        sdk = Path(os.getenv("ANDROID_HOME", Path.home() / "Library/Android/sdk"))
        candidates = sorted(
            sdk.glob("ndk/*/toolchains/llvm/prebuilt/*/bin/llvm-addr2line")
        )
        if not candidates:
            parser.error("Provide --addr2line /path/to/llvm-addr2line")
        tool = str(candidates[-1])
    subprocess.run([tool, "-afi", "-e", str(symbols), *addresses], check=True)


if __name__ == "__main__":
    main()
