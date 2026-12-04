#!/usr/bin/env python3
"""Patch existing word-clip seed JSONL: mark authorized channels as cleared.

Only rows that clearly belong to authorized channels (default: bob, volka)
are changed from pending_rights/review → cleared. Unrelated sample_film
rows stay untouched.

Detects channel via (in order):
  - video_url path segment misc/.../samples/{channel}/
  - video_id prefix ``{channel}_``
  - video_title prefix ``{channel}/``

Example:
  python tools/word_clips/clear_authorized_channel_licenses.py \\
    --input tools/word_clips/cache/oss_sample_seeds.jsonl \\
    --channels bob,volka \\
    --in-place
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def _channel_of(row: dict, channels: set[str]) -> str | None:
    url = str(row.get("video_url") or "").replace("\\", "/")
    vid = str(row.get("video_id") or "")
    title = str(row.get("video_title") or "")
    for ch in channels:
        needle = f"/{ch}/"
        if needle in f"/{url.strip('/')}/" or f"/samples/{ch}/" in f"/{url}/":
            return ch
        if vid.lower().startswith(f"{ch}_"):
            return ch
        if title.lower().startswith(f"{ch}/"):
            return ch
    return None


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--input", type=Path, required=True)
    p.add_argument(
        "--output",
        type=Path,
        help="Write here (default: stdout, or overwrite with --in-place)",
    )
    p.add_argument("--in-place", action="store_true")
    p.add_argument(
        "--channels",
        default="bob,volka",
        help="Authorized channel names to clear (comma-separated)",
    )
    args = p.parse_args(argv)

    channels = {c.strip().lower() for c in args.channels.split(",") if c.strip()}
    if not channels:
        print("no channels", file=sys.stderr)
        return 2
    if not args.input.is_file():
        print(f"missing: {args.input}", file=sys.stderr)
        return 2
    if args.in_place and args.output:
        print("use either --in-place or --output, not both", file=sys.stderr)
        return 2

    out_rows: list[str] = []
    counts: dict[str, int] = {ch: 0 for ch in sorted(channels)}
    other = 0
    already = 0
    for line in args.input.read_text(encoding="utf-8").splitlines():
        raw = line.strip()
        if not raw or raw.startswith("#"):
            continue
        row = json.loads(raw)
        ch = _channel_of(row, channels)
        if ch is None:
            other += 1
        elif str(row.get("license_status") or "") == "cleared":
            already += 1
        else:
            row["license_status"] = "cleared"
            counts[ch] = counts.get(ch, 0) + 1
        out_rows.append(json.dumps(row, ensure_ascii=False))

    text = "\n".join(out_rows) + ("\n" if out_rows else "")
    if args.in_place:
        tmp = args.input.with_suffix(args.input.suffix + ".tmp")
        tmp.write_text(text, encoding="utf-8")
        tmp.replace(args.input)
        dest = str(args.input)
    elif args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text, encoding="utf-8")
        dest = str(args.output)
    else:
        sys.stdout.write(text)
        dest = "stdout"

    cleared_total = sum(counts.values())
    print(
        f"cleared={cleared_total} by_channel={counts} "
        f"already_cleared={already} other_unchanged={other} → {dest}",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
