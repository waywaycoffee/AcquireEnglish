#!/usr/bin/env python3
"""Seed shared softsubs for BVids listed in video_column_collections_bvids.txt.

Wrapper around seed_recommended_bilibili_subs.py so column-plan BV sets
can be precomputed on ECS without hand-typing --bvid flags.

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/subtitle/seed_column_plan_subs.py --dry-run
  .venv/bin/python /opt/acquireenglish/tools/subtitle/seed_column_plan_subs.py
"""

from __future__ import annotations

import argparse
import asyncio
import sys
from pathlib import Path


def _repo_root() -> Path:
    here = Path(__file__).resolve()
    for parent in here.parents:
        if (parent / "services" / "api" / "app").is_dir():
            return parent
    return Path("/opt/acquireenglish")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--max-pages", type=int, default=3)
    parser.add_argument(
        "--bvids-file",
        type=Path,
        default=None,
        help="Default: services/api/data/video_column_collections_bvids.txt",
    )
    args = parser.parse_args()

    root = _repo_root()
    bvids_file = args.bvids_file or (
        root / "services" / "api" / "data" / "video_column_collections_bvids.txt"
    )
    if not bvids_file.is_file():
        print(f"missing {bvids_file}")
        return 1
    bvids = [
        line.strip()
        for line in bvids_file.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]
    if not bvids:
        print("empty bvid list")
        return 1

    # Reuse the existing seeder entrypoint.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import seed_recommended_bilibili_subs as seeder

    ns = argparse.Namespace(bvid=bvids, max_pages=args.max_pages, dry_run=args.dry_run)
    return asyncio.run(seeder.amain(ns))


if __name__ == "__main__":
    raise SystemExit(main())
