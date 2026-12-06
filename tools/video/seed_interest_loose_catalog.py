#!/usr/bin/env python3
"""Seed interest/recommend 散片 into video_classified_catalog.json.

Existing series/package rows stay untouched (follow / learn). This script adds
duplicate *loose* rows that share OSS media (or B 站 BVID) so interest rails
and pipeline interest_supply are no longer empty.

Usage:
  python3 tools/video/seed_interest_loose_catalog.py
  python3 tools/video/seed_interest_loose_catalog.py --dry-run
"""

from __future__ import annotations

import argparse
import json
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "services" / "api" / "data"
CATALOG = DATA / "video_classified_catalog.json"
PLAN = DATA / "video_column_collections_plan.json"
TAX = DATA / "video_taxonomy.json"

TOPICS = (
    "travel",
    "film",
    "gaming",
    "campus",
    "workplace",
    "tech",
    "daily_life",
)

# Titles must contain App taxonomy keywords (scoreFeed body must hit).
TOPIC_TITLE = {
    "travel": "Travel English · airport hotel sightseeing",
    "film": "Movie clip English · film drama series",
    "gaming": "Minecraft gameplay English · gaming walkthrough",
    "campus": "Campus life English · university student life",
    "workplace": "Business English · workplace meeting interview",
    "tech": "Tech review English · science news gadget",
    "daily_life": "Daily English · everyday routine vlog",
}

COLUMN_TO_TOPIC = {
    "interest_travel": "travel",
    "interest_drama": "film",
    "interest_games": "gaming",
    "interest_campus": "campus",
    "interest_business": "workplace",
    "interest_tech": "tech",
    "interest_daily": "daily_life",
}

# Prefer these OSS pools for loose clones (keep originals for learn/follow).
OSS_POOL_SERIES = (
    "see_talk",
    "walk",
    "desperate-housewives",
    "minecraft-easy-english",
)

TARGET_PER_TOPIC = 20

# 推荐栏要分层：A1 新人进来也得有片可看，B1 给进阶留一点。
# 缺口用同等级源片克隆补齐（复用媒体，不改原系列/课程行）。
LEVEL_TARGETS = {"A1": 30, "B1": 12}


def _load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _oss_redirect(rel: str) -> str:
    from urllib.parse import quote

    return f"/api/content/media/oss-redirect?rel={quote(rel.lstrip('/'), safe='')}"


def _bilibili_seeds(plan: dict) -> dict[str, list[dict]]:
    by_topic: dict[str, dict[str, dict]] = {t: {} for t in TOPICS}
    for cell in plan.get("cells") or []:
        topic = COLUMN_TO_TOPIC.get(str(cell.get("column_id") or ""))
        if not topic:
            continue
        for col in cell.get("collections") or []:
            bvid = str(col.get("bvid") or "").strip()
            if not bvid.startswith("BV"):
                continue
            if bvid in by_topic[topic]:
                continue
            by_topic[topic][bvid] = col
    return {t: list(m.values()) for t, m in by_topic.items()}


def _owned_media(items: list[dict]) -> set[str]:
    """已被追更新/学习（系列或课程包）占用的媒体——一个片源只能有一个归属。"""
    out: set[str] = set()
    for row in items:
        if not (row.get("series_id") or row.get("package_id")):
            continue
        rel = str(row.get("video_rel") or "").strip()
        if rel:
            out.add(rel)
    return out


def _oss_pool(items: list[dict]) -> list[dict]:
    owned = _owned_media(items)
    out: list[dict] = []
    for row in items:
        if row.get("demo_only"):
            continue
        if str(row.get("license_status") or "") != "cleared":
            continue
        rel = str(row.get("video_rel") or "").strip()
        if not rel or rel in owned:
            continue
        if row.get("series_id") or row.get("package_id"):
            continue
        out.append(row)
    # Stable order by topic then title.
    out.sort(key=lambda x: (str(x.get("title") or "")))
    return out


def _english_only(row: dict) -> bool:
    """推荐位可用：内容是英语 + 有英文字幕。

    与 services/api/app/services/classified_video_catalog._english_only_row 同口径：
    中文字幕轨允许存在（中英混排只放学习/课程位），但没有英语转写的不进推荐。
    """
    langs = {str(t).strip().lower() for t in (row.get("subtitle_langs") or [])}
    has_en = bool(str(row.get("subtitle_en_rel") or "").strip()) or "en" in langs
    if not has_en:
        return False
    lang = str(row.get("content_language") or "").strip().lower()
    if lang:
        return lang == "en"
    return True


def _assign_topics(n: int) -> list[str]:
    """Round-robin topics so each gets ~equal OSS clones."""
    if n <= 0:
        return []
    base, rem = divmod(n, len(TOPICS))
    counts = {t: base for t in TOPICS}
    for t in TOPICS[:rem]:
        counts[t] += 1
    # Flatten in topic order repeated.
    assigned: list[str] = []
    while len(assigned) < n:
        for t in TOPICS:
            if counts[t] > 0:
                assigned.append(t)
                counts[t] -= 1
                if len(assigned) >= n:
                    break
    return assigned


def _make_oss_loose(src: dict, topic: str, index: int) -> dict:
    rel = str(src.get("video_rel") or "").strip()
    src_id = str(src.get("id") or f"src-{index}")
    title_core = TOPIC_TITLE[topic]
    src_title = str(src.get("title") or "").strip() or src_id
    return {
        "id": f"loose-{topic}-{index:03d}-{src_id}"[:120],
        "title": f"{title_core} · {src_title}",
        "author": str(src.get("author") or "AcquireEnglish"),
        "skill_tag": src.get("skill_tag") or "oral_scene",
        "topic_tags": [topic],
        "series_id": None,
        "episode": src.get("episode"),
        "package_id": None,
        "level": src.get("level") or "A2",
        "ages": src.get("ages") or ["junior", "senior", "college", "adult"],
        "subtitle_langs": list(src.get("subtitle_langs") or []),
        "zh_status": src.get("zh_status") or "missing",
        "license_status": "cleared",
        "video_rel": rel,
        "subtitle_en_rel": src.get("subtitle_en_rel"),
        "subtitle_zh_rel": src.get("subtitle_zh_rel"),
        "cover_url": src.get("cover_url") or src.get("cover_rel"),
        "cover_rel": src.get("cover_rel"),
        "youtube_id": None,
        "duration_sec": src.get("duration_sec"),
        # Don't double-count OSS bytes/minutes in pipeline status.
        "size_bytes": None,
        "source": "interest_loose_seed",
        "source_type": "oss",
        "external_id": None,
        "watch_url": _oss_redirect(rel) if rel else None,
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": f"interest_{topic}",
        "derived_channels": ["interest", "recommend"],
        "notes": f"散片供给：复用 {src_id} 媒体，仅用于兴趣/推荐，不改原系列/课程包行",
    }


def _make_bili_loose(col: dict, topic: str, index: int) -> dict:
    bvid = str(col.get("bvid") or "").strip()
    title_zh = str(col.get("title_zh") or "").strip()
    title_core = TOPIC_TITLE[topic]
    return {
        "id": f"loose-bili-{topic}-{bvid}",
        "title": f"{title_core} · {title_zh}" if title_zh else title_core,
        "author": "B站英语候选",
        "skill_tag": "oral_scene",
        "topic_tags": [topic],
        "series_id": None,
        "episode": None,
        "package_id": None,
        "level": "A2",
        "ages": ["junior", "senior", "college", "adult"],
        "subtitle_langs": [],
        "zh_status": "missing",
        "license_status": "cleared",
        "video_rel": None,
        "subtitle_en_rel": None,
        "subtitle_zh_rel": None,
        "cover_url": col.get("cover_url"),
        "cover_rel": None,
        "youtube_id": None,
        "duration_sec": None,
        "size_bytes": None,
        "source": "interest_loose_seed",
        "source_type": "bilibili",
        "external_id": bvid,
        "watch_url": col.get("watch_url") or f"https://www.bilibili.com/video/{bvid}",
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": f"interest_{topic}",
        "derived_channels": ["interest", "recommend"],
        "notes": "散片供给：旧栏目计划 BVID 候选，进兴趣/推荐 feed",
    }


def _recompute_summary(cat: dict, tax: dict) -> None:
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    by_series = Counter((x.get("series_id") or "(none)") for x in items)
    by_skill = Counter(x.get("skill_tag") for x in items if x.get("skill_tag"))
    by_zh = Counter(x.get("zh_status") for x in items)
    by_derived = Counter(
        ch for x in items for ch in (x.get("derived_channels") or [])
    )
    by_source = Counter(str(x.get("source_type") or "oss") for x in items)
    ready = sum(
        1
        for x in items
        if x.get("catalog_ready")
        and not x.get("demo_only")
        and str(x.get("license_status") or "") == "cleared"
    )
    cat["summary"] = {
        "video_items": len(items),
        "catalog_ready": ready,
        "not_ready": len(items) - ready,
        "by_series": dict(by_series),
        "by_skill_tag": dict(by_skill),
        "by_zh_status": dict(by_zh),
        "by_derived_channel": dict(by_derived),
        "by_source_type": dict(by_source),
        "srt_only_packages": len(cat.get("srt_only_packages") or []),
        "oss_mp4_total": sum(1 for x in items if x.get("video_rel")),
        "reco50_authorized": (cat.get("summary") or {}).get("reco50_authorized", 50),
        "interest_loose_seeded": sum(
            1 for x in items if x.get("source") == "interest_loose_seed"
        ),
        "taxonomy_version": tax.get("version"),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--per-topic", type=int, default=TARGET_PER_TOPIC)
    args = ap.parse_args()

    cat = _load(CATALOG)
    plan = _load(PLAN)
    tax = _load(TAX)
    items: list[dict] = [
        x for x in (cat.get("items") or []) if isinstance(x, dict)
    ]

    # Drop previous seed rows so re-runs are idempotent.
    kept = [x for x in items if x.get("source") != "interest_loose_seed"]
    removed = len(items) - len(kept)

    bili = _bilibili_seeds(plan)
    pool = _oss_pool(kept)

    seeded: list[dict] = []
    seen_ids: set[str] = {str(x.get("id") or "") for x in kept}
    by_topic_count: Counter[str] = Counter()
    cloned_src: set[str] = set()

    # 1) B 站候选散片（每题材去重 BVID；同一 BV 全清单只算一段媒体）
    seen_bvid: set[str] = set()
    for topic in TOPICS:
        for i, col in enumerate(bili.get(topic) or [], start=1):
            bvid = str(col.get("bvid") or "").strip()
            if bvid in seen_bvid:
                continue
            row = _make_bili_loose(col, topic, i)
            if row["id"] in seen_ids:
                continue
            seen_bvid.add(bvid)
            seen_ids.add(row["id"])
            seeded.append(row)
            by_topic_count[topic] += 1

    # 2) OSS 克隆：先按 round-robin 铺，再把剩余补给未满题材
    topics_for_pool = _assign_topics(len(pool))
    oss_index = 0
    unused_pool: list[dict] = []
    for src, topic in zip(pool, topics_for_pool):
        if by_topic_count[topic] >= args.per_topic:
            unused_pool.append(src)
            continue
        row = _make_oss_loose(src, topic, oss_index)
        oss_index += 1
        if row["id"] in seen_ids:
            unused_pool.append(src)
            continue
        seen_ids.add(row["id"])
        seeded.append(row)
        by_topic_count[topic] += 1
        cloned_src.add(str(src.get("id") or ""))

    for src in unused_pool:
        thin = [t for t in TOPICS if by_topic_count[t] < args.per_topic]
        if not thin:
            break
        topic = min(thin, key=lambda t: by_topic_count[t])
        row = _make_oss_loose(src, topic, oss_index)
        oss_index += 1
        row["id"] = f"loose-{topic}-{oss_index:03d}-{src.get('id')}"[:120]
        if row["id"] in seen_ids:
            continue
        seen_ids.add(row["id"])
        seeded.append(row)
        by_topic_count[topic] += 1
        cloned_src.add(str(src.get("id") or ""))

    # 3) 等级补位：A1/B1 供给不足时按该等级源片克隆，让分层推荐真正生效
    #    仍受两条硬约束：媒体不得已被系列/课程占用；必须纯英文。
    owned = _owned_media(kept)
    for lvl, target in LEVEL_TARGETS.items():
        have = sum(1 for x in seeded if str(x.get("level") or "").upper() == lvl)
        if have >= target:
            continue
        rows = [
            x
            for x in kept
            if str(x.get("level") or "").upper() == lvl
            and not x.get("demo_only")
            and str(x.get("license_status") or "") == "cleared"
            and str(x.get("video_rel") or "").strip()
            and str(x.get("video_rel") or "").strip() not in owned
            and _english_only(x)
            and str(x.get("id") or "") not in cloned_src
        ]
        rows.sort(
            key=lambda x: (
                str(x.get("series_id") or x.get("package_id") or ""),
                int(x.get("episode") or 0),
                str(x.get("title") or ""),
            )
        )
        for src in rows:
            if have >= target:
                break
            topic = next(
                (t for t in (src.get("topic_tags") or []) if t in TOPICS), "daily_life"
            )
            row = _make_oss_loose(src, topic, oss_index)
            oss_index += 1
            if row["id"] in seen_ids:
                continue
            seen_ids.add(row["id"])
            seeded.append(row)
            by_topic_count[topic] += 1
            cloned_src.add(str(src.get("id") or ""))
            have += 1

    new_items = kept + seeded
    cat["items"] = new_items
    cat["generated_at"] = datetime.now(timezone.utc).isoformat()
    cat["taxonomy_version"] = tax.get("version")
    _recompute_summary(cat, tax)

    print(
        f"removed_old_seed={removed} seeded={len(seeded)} "
        f"total_items={len(new_items)} ready={cat['summary']['catalog_ready']}"
    )
    print("interest_supply:", dict(by_topic_count))
    print(
        "level_supply:",
        dict(Counter(str(x.get("level") or "?") for x in seeded)),
    )
    print("derived:", cat["summary"].get("by_derived_channel"))

    if args.dry_run:
        return 0

    CATALOG.write_text(
        json.dumps(cat, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {CATALOG}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
