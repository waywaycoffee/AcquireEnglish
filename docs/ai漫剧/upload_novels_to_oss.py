#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Upload T-W1 novel outputs to Aliyun OSS (run on ECS with OSS_* configured).

Default keys under ``media/misc/ai-novels/tw1/``:
  books/*.md
  books_index.json
  books_seed.json
  skip_delisted_books.json (if present)

Usage (on ECS):
  cd /opt/acquireenglish/services/api
  .venv/bin/python ../../docs/ai漫剧/upload_novels_to_oss.py
  # or only changed files:
  .venv/bin/python ../../docs/ai漫剧/upload_novels_to_oss.py --only-stems 031,038,047
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
API = REPO / "services" / "api"
if str(API) not in sys.path:
    sys.path.insert(0, str(API))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--prefix", default="misc/ai-novels/tw1",
                    help="media-cache-relative OSS prefix")
    ap.add_argument("--skip-existing", action="store_true", default=True)
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--only-stems", default="",
                    help="Comma stems like 031_重生_那一天的人 (md basename without .md)")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)

    from app.services import oss_storage

    if not oss_storage.oss_configured():
        print("OSS not configured (OSS_* in services/api/.env)", file=sys.stderr)
        return 2

    prefix = args.prefix.strip().strip("/")
    only = {s.strip() for s in args.only_stems.split(",") if s.strip()}

    files: list[tuple[Path, str]] = []
    books_dir = HERE / "books"
    for p in sorted(books_dir.glob("*.md")):
        stem = p.stem
        if only and stem not in only and not any(stem.startswith(x) for x in only):
            continue
        files.append((p, f"{prefix}/books/{p.name}"))

    for name in ("books_index.json", "books_seed.json"):
        p = HERE / name
        if p.is_file() and not only:
            files.append((p, f"{prefix}/{name}"))

    skip = HERE / "_llm_work" / "skip_delisted_books.json"
    if skip.is_file() and not only:
        files.append((skip, f"{prefix}/skip_delisted_books.json"))

    uploaded = skipped = errors = 0
    for local, rel in files:
        # JSON 索引每次强制刷新；md 在 --skip-existing 时可跳过已有对象
        refresh_always = local.suffix.lower() == ".json"
        if args.skip_existing and not args.force and not refresh_always:
            try:
                if oss_storage.object_exists(rel):
                    print(f"skip {rel}")
                    skipped += 1
                    continue
            except Exception as e:  # noqa: BLE001
                print(f"exists-check fail {rel}: {e}")

        ctype = "text/markdown; charset=utf-8" if local.suffix == ".md" else "application/json; charset=utf-8"
        print(f"{'dry ' if args.dry_run else ''}upload {rel} ({local.stat().st_size} bytes)")
        if args.dry_run:
            continue
        try:
            oss_storage.put_file(rel, local, content_type=ctype)
            uploaded += 1
        except Exception as e:  # noqa: BLE001
            print(f"ERROR {rel}: {e}", file=sys.stderr)
            errors += 1

    print(f"done uploaded={uploaded} skipped={skipped} errors={errors} total={len(files)}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
