#!/usr/bin/env python3
"""Seed shared_bilibili_subtitles from OSS srt files referenced by the catalog.

Why: the OSS objects (``subtitles/bilibili/<BV>/en.srt`` / ``zh.srt``) exist,
but the shared cache (PostgreSQL ``shared_bilibili_subtitles``) has no row for
many catalog Bilibili entries, so the player lookup returns 404 and the App
falls back to the "画面内已有字幕（硬字幕）" hint.

Run on ECS from services/api with the app venv:

  cd /opt/acquireenglish/services/api
  set -a && . ./.env && set +a
  ./.venv/bin/python /opt/acquireenglish/tools/subtitle/seed_shared_from_oss.py --dry-run
  ./.venv/bin/python /opt/acquireenglish/tools/subtitle/seed_shared_from_oss.py
"""

from __future__ import annotations

import argparse
import asyncio
import collections
import json
import sys
from pathlib import Path

_API_ROOT = Path("/opt/acquireenglish/services/api")
if _API_ROOT.is_dir():
    sys.path.insert(0, str(_API_ROOT))

from sqlalchemy import func, select  # noqa: E402

from app.database import SessionLocal, engine  # noqa: E402
from app.models import SharedBilibiliSubtitle  # noqa: E402
from app.services import oss_storage  # noqa: E402
from app.shared_subtitle_store import (  # noqa: E402
    parse_bvid_page,
    upsert_shared_bilibili_pack,
)

CATALOG = Path("/opt/acquireenglish/services/api/data/video_classified_catalog.json")


async def _existing_keys() -> set[tuple[str, int]]:
    async with SessionLocal() as db:
        rows = (await db.execute(select(SharedBilibiliSubtitle.bvid, SharedBilibiliSubtitle.page))).all()
    return {(str(bvid).upper(), int(page)) for bvid, page in rows}


async def _run(dry_run: bool, limit: int | None, only_zh: bool) -> int:
    if not oss_storage.oss_configured():
        print("OSS not configured — source .env first (set -a && . ./.env && set +a)")
        return 2
    if not CATALOG.is_file():
        print("catalog missing:", CATALOG)
        return 2

    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    bili = [it for it in catalog.get("items", []) if (it.get("source_type") or "") == "bilibili"]
    have = await _existing_keys()
    print(f"catalog bilibili rows={len(bili)} shared rows={len(have)}")

    reason_hist: collections.Counter[str] = collections.Counter()
    stored = 0
    targets = 0
    for item in bili:
        eid = str(item.get("external_id") or "").strip()
        if not eid:
            continue
        bvid, page = parse_bvid_page(eid)
        if (bvid.upper(), page) in have:
            reason_hist["already in shared cache"] += 1
            continue
        en_rel = str(item.get("subtitle_en_rel") or "").strip()
        zh_rel = str(item.get("subtitle_zh_rel") or "").strip()
        if not en_rel:
            reason_hist["no subtitle_en_rel"] += 1
            continue
        if limit is not None and targets >= limit:
            reason_hist["limit reached"] += 1
            continue
        targets += 1

        if not oss_storage.object_exists(en_rel):
            reason_hist["en srt object missing"] += 1
            continue
        en_srt = oss_storage.get_bytes(en_rel).decode("utf-8", errors="ignore")
        zh_srt = ""
        if zh_rel:
            if oss_storage.object_exists(zh_rel):
                zh_srt = oss_storage.get_bytes(zh_rel).decode("utf-8", errors="ignore")
            else:
                reason_hist["zh srt object missing"] += 1
        if only_zh and not zh_srt.strip():
            reason_hist["zh-only requested but zh empty"] += 1
            continue

        if dry_run:
            print(f"[dry] {bvid} p{page} en={len(en_srt)}B zh={len(zh_srt)}B")
            reason_hist["would store"] += 1
            continue

        async with SessionLocal() as db:
            result = await upsert_shared_bilibili_pack(
                db,
                bvid=bvid,
                page=page,
                duration_sec=item.get("duration_sec"),
                subtitle_en_srt=en_srt,
                subtitle_zh_srt=zh_srt or None,
                title=str(item.get("title") or "") or None,
                source_origin="mixed",
                commit=True,
            )
        if result.stored:
            stored += 1
            have.add((bvid.upper(), page))
        else:
            reason_hist[f"upsert rejected: {result.reason or 'unknown'}"] += 1

    print("--- summary ---")
    print("stored", stored, "targets", targets, "dry_run", dry_run)
    for reason, count in reason_hist.most_common():
        print(f"  {reason}: {count}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit", type=int, default=None)
    parser.add_argument("--zh-only", dest="only_zh", action="store_true", help="skip rows without ZH")
    args = parser.parse_args()

    async def _main() -> int:
        try:
            return await _run(args.dry_run, args.limit, args.only_zh)
        finally:
            await engine.dispose()

    return asyncio.run(_main())


if __name__ == "__main__":
    raise SystemExit(main())
