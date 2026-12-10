#!/usr/bin/env python3
"""Copy remaining RAZ source PDFs from OpenList onto OSS.

Skips a book when its tapbook directory already exists or the PDF object is
already stored. Does not build page images or audio; that stays on the
local RAZ importer. Run on the ECS with the API virtualenv:

  cd /opt/acquireenglish/services/api
  PYTHONPATH=. .venv/bin/python /opt/acquireenglish/tools/reading/import_raz_pdfs_to_oss.py \
    --manifest /tmp/raz_manifest.csv
"""
from __future__ import annotations

import argparse
import asyncio
import csv
import sys
import time
from pathlib import Path

from app.services import oss_storage
from app.services.openlist_client import OpenListClient

OPENLIST_ROOT = "/ae-u44-baidu/分级阅读/RAZ_PDF点读版"
TAPBOOKS = Path("/opt/acquireenglish/services/api/media/reading/tapbooks")


def log(message: str) -> None:
    print(message, flush=True)


def call_with_retry(action, label: str):
    """OSS lookups sit outside the per-book try; a DNS blip must not stop the run."""
    delay = 5
    for attempt in range(1, 6):
        try:
            return action()
        except Exception as exc:  # noqa: BLE001
            if attempt == 5:
                raise
            log(f"retry {label} {attempt} {type(exc).__name__}")
            time.sleep(delay)
            delay = min(delay * 2, 60)
    raise RuntimeError(label)


async def upload_one(client: OpenListClient, row: dict[str, str], tmp: Path) -> str:
    book_id = row["book_id"]
    relative = f"reading/raz-pdf/{book_id}.pdf"
    if call_with_retry(lambda: oss_storage.object_exists(relative), book_id):
        return "skip-oss"
    if (TAPBOOKS / book_id).is_dir():
        return "skip-tapbook"
    src = f"{OPENLIST_ROOT}/{row['source_rel']}"
    delay = 5
    data = b""
    for attempt in range(1, 6):
        try:
            data = await client.download_bytes(src, max_bytes=80 * 1024 * 1024)
            break
        except Exception as exc:  # noqa: BLE001
            if attempt == 5:
                raise
            log(f"retry download {book_id} {attempt} {type(exc).__name__}")
            await asyncio.sleep(delay)
            delay = min(delay * 2, 60)
    tmp.write_bytes(data)
    try:
        call_with_retry(
            lambda: oss_storage.put_file(relative, tmp, content_type="application/pdf"),
            book_id,
        )
    finally:
        tmp.unlink(missing_ok=True)
    return f"ok {len(data)}"


async def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--sleep", type=float, default=0.4)
    args = parser.parse_args()
    if not oss_storage.oss_configured():
        raise SystemExit("OSS is not configured")
    rows = list(csv.DictReader(args.manifest.open(encoding="utf-8-sig")))
    client = OpenListClient()
    tmp = Path("/tmp/raz-pdf-upload.pdf")
    done = skipped = failed = 0
    queued = 0
    for row in rows:
        book_id = row["book_id"]
        try:
            already = (TAPBOOKS / book_id).is_dir() or call_with_retry(
                lambda: oss_storage.object_exists(f"reading/raz-pdf/{book_id}.pdf"), book_id
            )
        except Exception as exc:  # noqa: BLE001
            failed += 1
            log(f"FAIL {book_id} {type(exc).__name__}: {exc}"[:300])
            continue
        if already:
            skipped += 1
            continue
        queued += 1
        if args.limit and queued > args.limit:
            break
        started = time.monotonic()
        try:
            status = await upload_one(client, row, tmp)
        except Exception as exc:  # noqa: BLE001
            failed += 1
            log(f"FAIL {book_id} {type(exc).__name__}: {exc}"[:300])
            continue
        if status.startswith("ok"):
            done += 1
        else:
            skipped += 1
        log(f"{status} {book_id} {round(time.monotonic() - started, 1)}s")
        time.sleep(args.sleep)
    log(f"finished uploaded={done} skipped={skipped} failed={failed} queued_seen={queued}")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    asyncio.run(main())
