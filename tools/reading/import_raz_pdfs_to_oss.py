#!/usr/bin/env python3
"""Copy remaining RAZ source PDFs from OpenList onto OSS.

Skips a book when its tapbook directory already exists or the PDF object is
already stored. Lists OSS once up front (no per-book HEAD). Forces the public
OSS endpoint so flaky VPC-internal DNS cannot stall the run.

Does not build page images or audio; that stays on the local RAZ importer.

Run on the ECS with the API virtualenv:

  cd /opt/acquireenglish/services/api
  PYTHONPATH=. .venv/bin/python /opt/acquireenglish/tools/reading/import_raz_pdfs_to_oss.py \
    --manifest /tmp/raz_manifest.csv
"""
from __future__ import annotations

import argparse
import asyncio
import csv
import os
import sys
import time
from pathlib import Path

# Prefer public OSS before app.settings reads .env (internal VIP DNS is flaky
# when Tailscale claims the 100.64/10 CGNAT range used by Aliyun).
os.environ["OSS_INTERNAL_ENDPOINT"] = ""

from app.services import oss_storage
from app.services.openlist_client import OpenListClient

OPENLIST_ROOT = "/ae-u44-baidu/分级阅读/RAZ_PDF点读版"
TAPBOOKS = Path("/opt/acquireenglish/services/api/media/reading/tapbooks")
TMP_DIR = Path("/opt/acquireenglish/services/api/media/tmp/raz-pdf-upload")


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


def list_existing_oss_pdfs() -> set[str]:
    """One prefix listing beats thousands of object_exists HEAD calls."""
    import oss2

    oss_storage.clear_bucket_cache()
    bucket = oss_storage._bucket()
    key_prefix = oss_storage.object_key_for_relative("reading/raz-pdf/")
    log(f"listing {key_prefix}")
    found: set[str] = set()
    for i, obj in enumerate(oss2.ObjectIterator(bucket, prefix=key_prefix), 1):
        if obj.key.endswith(".pdf"):
            found.add(obj.key.rsplit("/", 1)[-1][:-4])
        if i % 200 == 0:
            log(f"listed {i} pdfs={len(found)}")
    log(f"oss_pdf_count {len(found)}")
    return found


async def upload_one(
    client: OpenListClient,
    row: dict[str, str],
    tmp: Path,
) -> str:
    book_id = row["book_id"]
    relative = f"reading/raz-pdf/{book_id}.pdf"
    src = f"{OPENLIST_ROOT}/{row['source_rel']}"
    delay = 8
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
            delay = min(delay * 2, 90)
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
    parser.add_argument("--sleep", type=float, default=0.2)
    args = parser.parse_args()
    if not oss_storage.oss_configured():
        raise SystemExit("OSS is not configured")

    rows = list(csv.DictReader(args.manifest.open(encoding="utf-8-sig")))
    oss_ids = list_existing_oss_pdfs()
    tap_ids = (
        {p.name for p in TAPBOOKS.iterdir() if p.is_dir()}
        if TAPBOOKS.exists()
        else set()
    )
    log(f"tapbook_dirs {len(tap_ids)} manifest {len(rows)}")

    missing = [
        row
        for row in rows
        if row.get("book_id") and row["book_id"] not in oss_ids and row["book_id"] not in tap_ids
    ]
    skipped = len(rows) - len(missing)
    todo = missing[: args.limit] if args.limit else missing
    log(f"todo {len(todo)} (missing={len(missing)})")

    client = OpenListClient()
    TMP_DIR.mkdir(parents=True, exist_ok=True)
    done = failed = 0

    for idx, row in enumerate(todo, 1):
        book_id = row["book_id"]
        tmp = TMP_DIR / f"{book_id}.pdf"
        started = time.monotonic()
        try:
            status = await upload_one(client, row, tmp)
        except Exception as exc:  # noqa: BLE001
            failed += 1
            log(f"FAIL {book_id} {type(exc).__name__}: {exc}"[:300])
            continue
        if status.startswith("ok"):
            done += 1
            oss_ids.add(book_id)
        log(f"{status} {book_id} {round(time.monotonic() - started, 1)}s done={done}/{len(todo)} fail={failed}")
        if idx % 25 == 0:
            log(f"progress idx={idx}/{len(todo)} done={done} fail={failed}")
        time.sleep(args.sleep)

    log(f"finished uploaded={done} skipped={skipped} failed={failed} queued_seen={len(todo)}")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    asyncio.run(main())
