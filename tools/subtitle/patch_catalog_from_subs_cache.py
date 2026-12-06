#!/usr/bin/env python3
"""Update video_classified_catalog.json subtitle fields from local cache SRTs.

Matches cache files named ``{item_id}.en.srt`` / ``.zh.srt`` to catalog ids,
sets subtitle_langs / zh_status / subtitle_*_rel, and refreshes summary counts.
Also mirrors fields onto interest_loose_seed clones that share the same video_rel.
"""

from __future__ import annotations

import argparse
import json
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
CACHE = REPO / "tools" / "subtitle" / "cache" / "missing_subs"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", type=Path, default=CATALOG)
    ap.add_argument("--cache", type=Path, default=CACHE)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    cat = json.loads(args.catalog.read_text(encoding="utf-8"))
    items = [x for x in cat.get("items") or [] if isinstance(x, dict)]
    by_id = {str(x.get("id") or ""): x for x in items}

    updated = 0
    rel_langs: dict[str, list[str]] = {}
    for en in sorted(args.cache.glob("*.en.srt")):
        item_id = en.name[: -len(".en.srt")]
        row = by_id.get(item_id)
        if not row:
            continue
        zh = args.cache / f"{item_id}.zh.srt"
        langs: list[str] = ["en"]
        stem = str(row.get("video_rel") or "")[: -len(".mp4")]
        row["subtitle_en_rel"] = f"{stem}.en.srt" if stem else row.get("subtitle_en_rel")
        if zh.exists() and zh.stat().st_size > 0:
            langs.append("zh")
            row["subtitle_zh_rel"] = f"{stem}.zh.srt" if stem else row.get("subtitle_zh_rel")
            row["zh_status"] = "ready"
        else:
            row["zh_status"] = row.get("zh_status") or "pending"
        row["subtitle_langs"] = langs
        row["subtitle_source"] = row.get("subtitle_source") or "faster-whisper"
        if row.get("video_rel"):
            rel_langs[str(row["video_rel"])] = list(langs)
        updated += 1

    # Propagate to loose clones sharing the same OSS media.
    mirrored = 0
    for row in items:
        rel = str(row.get("video_rel") or "")
        if not rel or rel not in rel_langs:
            continue
        if row.get("source") != "interest_loose_seed":
            continue
        langs = rel_langs[rel]
        row["subtitle_langs"] = list(langs)
        stem = rel[: -len(".mp4")]
        row["subtitle_en_rel"] = f"{stem}.en.srt"
        if "zh" in langs:
            row["subtitle_zh_rel"] = f"{stem}.zh.srt"
            row["zh_status"] = "ready"
        mirrored += 1

    by_zh = Counter(x.get("zh_status") for x in items)
    summary = cat.get("summary") or {}
    summary["by_zh_status"] = dict(by_zh)
    cat["summary"] = summary
    cat["generated_at"] = datetime.now(timezone.utc).isoformat()

    print(f"updated={updated} mirrored_loose={mirrored} by_zh={dict(by_zh)}")
    if args.dry_run:
        return 0
    args.catalog.write_text(
        json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"wrote {args.catalog}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
