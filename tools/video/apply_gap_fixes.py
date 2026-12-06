#!/usr/bin/env python3
"""Apply cover / zh-subtitle / gap-ASR results to video_classified_catalog.json.

Inputs (all optional, JSON {"ok": {id: rel}, "fail": {...}}):
  --cover-map   backfill_catalog_covers.py output       → cover_rel (+ cover_url cleared if broken)
  --zh-map      translate_pending_zh_ecs.py output      → subtitle_zh_rel, zh_status=ready
  --gap-en      JSON {id: en_rel} for ASR'd episodes    → subtitle_en_rel, en_status=ready
  --gap-zh-map  zh map for those episodes
  --drop        item ids to drop (huge anthologies ASR cannot cover)

Then recomputes `summary` (keeps unrelated summary keys) and bumps generated_at.
"""
from __future__ import annotations

import argparse
import json
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2] if len(Path(__file__).resolve().parents) > 2 else Path("/opt/acquireenglish")
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
TAXONOMY = REPO / "services" / "api" / "data" / "video_taxonomy.json"


def load_map(p: Path | None) -> dict[str, str]:
    if not p or not p.is_file():
        return {}
    d = json.loads(p.read_text(encoding="utf-8"))
    return dict(d.get("ok") or d)


def add_lang(row: dict, lang: str) -> None:
    langs = [str(x) for x in (row.get("subtitle_langs") or [])]
    if lang not in langs:
        langs.append(lang)
    row["subtitle_langs"] = sorted(set(langs), key=lambda x: (x != "en", x))


def is_ready(row: dict) -> bool:
    if row.get("catalog_ready") is False:
        return False
    return str(row.get("license_status") or "") == "cleared"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cover-map", type=Path)
    ap.add_argument("--zh-map", type=Path, action="append", default=[])
    ap.add_argument("--gap-en", type=Path)
    ap.add_argument("--gap-zh-map", type=Path)
    ap.add_argument("--drop", action="append", default=[])
    ap.add_argument("--catalog", type=Path, default=CATALOG)
    ap.add_argument("--taxonomy", type=Path, default=TAXONOMY)
    args = ap.parse_args()
    CATALOG_PATH, TAXONOMY_PATH = args.catalog, args.taxonomy

    cat = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    items = cat["items"]
    by_id = {i["id"]: i for i in items}
    stats = Counter()

    for iid, rel in load_map(args.cover_map).items():
        row = by_id.get(iid)
        if not row:
            continue
        row["cover_rel"] = rel
        stats["cover"] += 1

    zh: dict[str, str] = {}
    for p in args.zh_map:
        zh.update(load_map(p))
    zh.update(load_map(args.gap_zh_map))
    for iid, rel in zh.items():
        row = by_id.get(iid)
        if not row:
            continue
        row["subtitle_zh_rel"] = rel
        row["zh_status"] = "ready"
        add_lang(row, "zh")
        stats["zh"] += 1

    if args.gap_en and args.gap_en.is_file():
        for iid, rel in json.loads(args.gap_en.read_text()).items():
            row = by_id.get(iid)
            if not row:
                continue
            row["subtitle_en_rel"] = rel
            row["en_status"] = "ready"
            add_lang(row, "en")
            stats["en"] += 1

    dropped = []
    if args.drop:
        keep = []
        for row in items:
            if row["id"] in set(args.drop):
                dropped.append(row["id"])
            else:
                keep.append(row)
        cat["items"] = items = keep
        s = cat.setdefault("summary", {})
        s["asr_skip_anthology_dropped"] = sorted(
            set(s.get("asr_skip_anthology_dropped") or []) | set(dropped)
        )
        s["asr_skip_anthology_at"] = datetime.now(timezone.utc).isoformat()
        stats["dropped"] = len(dropped)

    old = dict(cat.get("summary") or {})
    tax = json.loads(TAXONOMY_PATH.read_text(encoding="utf-8")) if TAXONOMY_PATH.is_file() else {}
    ready = sum(1 for x in items if is_ready(x))
    new = {
        "video_items": len(items),
        "catalog_ready": ready,
        "not_ready": len(items) - ready,
        "by_series": dict(Counter((x.get("series_id") or "(none)") for x in items)),
        "by_skill_tag": dict(Counter(x["skill_tag"] for x in items if x.get("skill_tag"))),
        "by_zh_status": dict(Counter(x.get("zh_status") for x in items)),
        "by_derived_channel": dict(
            Counter(ch for x in items for ch in (x.get("derived_channels") or []))
        ),
        "by_source_type": dict(Counter(str(x.get("source_type") or "oss") for x in items)),
        "srt_only_packages": len(cat.get("srt_only_packages") or []),
        "oss_mp4_total": sum(1 for x in items if x.get("video_rel")),
        "taxonomy_version": tax.get("version") or old.get("taxonomy_version"),
        "ingest_tool": old.get("ingest_tool", "ingest_video"),
    }
    for k, v in old.items():
        new.setdefault(k, v)
    new["video_items"] = len(items)
    cat["summary"] = new
    cat["generated_at"] = datetime.now(timezone.utc).isoformat()

    tmp = CATALOG_PATH.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(cat, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    tmp.replace(CATALOG_PATH)
    print("applied", dict(stats), "items", len(items), "ready", ready)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
