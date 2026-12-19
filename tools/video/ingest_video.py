#!/usr/bin/env python3
"""视频入库专用工具（V1.3：源站播视频，OSS 存字幕）。

唯一入口，负责：
  1) 看缺口（兴趣 × 级别矩阵）
  2) 从计划 / URL 写入事实层 catalog 行（bilibili / youtube / openlist / oss）
  3) **skill-analyze**：软字幕 → classify → keep/review/drop 确认清单（先分析后补字幕）
  4) 挂上 EN/ZH 外挂字幕路径（本地文件可经 ECS 自动上传 OSS）— 须清单确认后再做
  5) **backfill-subs** / **auto-pipeline**：确认 KEEP 后软字幕→DeepSeek→OSS→再判别（无二次确认）
  6) 同步 catalog 到 ECS

技能工作流顺序（对齐 PRD V1.3）：
  grill/teach goals → curate whitelist → softsub/transcribe → classify 事实层
  → 人工确认清单 → backfill-subs / attach-subs/--push-oss
  → skill-analyze --reanalyze（字幕齐后校正 CEFR/栏目）
  VEA 不做美学选片。

用法：
  python3 tools/video/ingest_video.py gaps
  python3 tools/video/ingest_video.py fill-from-plan [--dry-run] [--per-cell 2]
  python3 tools/video/ingest_video.py add --source bilibili --id BV1xxx \\
      --title '...' --topic travel --level A1 [--watch-url ...]
  python3 tools/video/ingest_video.py skill-analyze --prefer-short --limit 80 --write-catalog
  python3 tools/video/ingest_video.py backfill-subs --ssh-host acquireenglish-ts
  python3 tools/video/ingest_video.py auto-pipeline --ssh-host acquireenglish-ts
  python3 tools/video/ingest_video.py attach-subs --id loose-bili-BV1xxx \\
      --en path/en.srt [--zh path/zh.srt] [--push-oss]
  python3 tools/video/ingest_video.py sync-ecs
  python3 tools/video/ingest_video.py self-check
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "services" / "api" / "data"
CATALOG = DATA / "video_classified_catalog.json"
TAXONOMY = DATA / "video_taxonomy.json"
PLAN = DATA / "video_column_collections_plan.json"
QUEUE = REPO / "tools" / "video" / "data" / "ingest_queue.jsonl"
WORK = REPO / "tools" / "video" / ".work" / "ingest"

TOPICS = (
    "travel",
    "film",
    "gaming",
    "campus",
    "workplace",
    "tech",
    "daily_life",
)
LEVELS = ("A0", "A1", "A2", "B1", "B2", "C1")
SOURCE_TYPES = frozenset({"oss", "bilibili", "youtube", "openlist"})

COLUMN_TO_TOPIC = {
    "interest_travel": "travel",
    "interest_drama": "film",
    "interest_film": "film",
    "interest_games": "gaming",
    "interest_game": "gaming",
    "interest_campus": "campus",
    "interest_business": "workplace",
    "interest_work": "workplace",
    "interest_tech": "tech",
    "interest_daily": "daily_life",
}

LEVEL_MAP = {
    "zero": "A0",
    "a0": "A0",
    "a1": "A1",
    "a2": "A2",
    "b1": "B1",
    "b2": "B2",
    "c1": "C1",
    "c2": "C2",
}

TOPIC_TITLE = {
    "travel": "Travel English · airport hotel sightseeing",
    "film": "Movie clip English · film drama series",
    "gaming": "Minecraft gameplay English · gaming walkthrough",
    "campus": "Campus life English · university student life",
    "workplace": "Business English · workplace meeting interview",
    "tech": "Tech review English · science news gadget",
    "daily_life": "Daily English · everyday routine vlog",
}

# 兴趣栏每格最低条数（fill-from-plan 目标）
DEFAULT_PER_CELL = 2


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _load_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def _save_json(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _norm_level(raw: str | None) -> str:
    key = str(raw or "").strip()
    if not key:
        return "A2"
    mapped = LEVEL_MAP.get(key.lower())
    if mapped:
        return mapped
    upper = key.upper()
    return upper if upper in LEVELS or upper == "C2" else "A2"


def _has_en(row: dict[str, Any]) -> bool:
    langs = {str(t).strip().lower() for t in (row.get("subtitle_langs") or [])}
    return bool(str(row.get("subtitle_en_rel") or "").strip()) or "en" in langs


def _has_zh(row: dict[str, Any]) -> bool:
    langs = {str(t).strip().lower() for t in (row.get("subtitle_langs") or [])}
    if bool(str(row.get("subtitle_zh_rel") or "").strip()) or "zh" in langs:
        return True
    return str(row.get("zh_status") or "").strip().lower() == "ready"


def _is_loose(row: dict[str, Any]) -> bool:
    return not row.get("series_id") and not row.get("package_id")


def _is_ready(row: dict[str, Any]) -> bool:
    if row.get("demo_only"):
        return False
    if str(row.get("license_status") or "") != "cleared":
        return False
    flag = row.get("catalog_ready")
    if flag is False:
        return False
    source = str(row.get("source_type") or "oss").strip().lower()
    if source == "oss":
        return bool(str(row.get("video_rel") or "").strip())
    return bool(str(row.get("external_id") or "").strip())


def _media_key(row: dict[str, Any]) -> str:
    return (
        str(row.get("video_rel") or "").strip()
        or str(row.get("external_id") or "").strip()
        or str(row.get("id") or "").strip()
    )


def _owned_media(items: list[dict[str, Any]]) -> set[str]:
    out: set[str] = set()
    for row in items:
        if not (row.get("series_id") or row.get("package_id")):
            continue
        key = _media_key(row)
        if key:
            out.add(key)
    return out


def _recompute_summary(cat: dict[str, Any], tax: dict[str, Any]) -> None:
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    by_series = Counter((x.get("series_id") or "(none)") for x in items)
    by_skill = Counter(x.get("skill_tag") for x in items if x.get("skill_tag"))
    by_zh = Counter(x.get("zh_status") for x in items)
    by_derived = Counter(ch for x in items for ch in (x.get("derived_channels") or []))
    by_source = Counter(str(x.get("source_type") or "oss") for x in items)
    ready = sum(1 for x in items if _is_ready(x))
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
        "taxonomy_version": tax.get("version"),
        "ingest_tool": "ingest_video",
    }


def _matrix(
    items: list[dict[str, Any]],
    *,
    loose_only: bool = True,
    ready_only: bool = True,
) -> dict[tuple[str, str], list[dict[str, Any]]]:
    grid: dict[tuple[str, str], list[dict[str, Any]]] = defaultdict(list)
    for row in items:
        if loose_only and not _is_loose(row):
            continue
        if ready_only and not _is_ready(row):
            continue
        level = _norm_level(str(row.get("level") or ""))
        topics = [str(t).strip() for t in (row.get("topic_tags") or []) if str(t).strip()]
        if not topics:
            continue
        for topic in topics:
            if topic in TOPICS:
                grid[(topic, level)].append(row)
    return grid


def cmd_gaps(args: argparse.Namespace) -> int:
    cat = _load_json(CATALOG)
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    grid = _matrix(items)
    per = max(1, int(args.per_cell))
    print(f"兴趣散片矩阵（目标每格 ≥{per}，仅 catalog_ready）\n")
    header = f"{'topic':<12}" + "".join(f"{lv:>6}" for lv in LEVELS)
    print(header)
    print("-" * len(header))
    holes: list[str] = []
    for topic in TOPICS:
        cells = []
        for level in LEVELS:
            n = len(grid.get((topic, level), []))
            both = sum(1 for r in grid.get((topic, level), []) if _has_en(r) and _has_zh(r))
            en = sum(1 for r in grid.get((topic, level), []) if _has_en(r))
            mark = str(n)
            if n < per:
                mark = f"{n}!"
                holes.append(f"{topic}/{level}: {n}")
            cells.append(f"{mark:>6}")
            if args.verbose and n:
                print(
                    f"  # {topic}/{level}: n={n} en={en} both={both}",
                    file=sys.stderr,
                )
        print(f"{topic:<12}" + "".join(cells))
    print()
    loose = [x for x in items if _is_loose(x) and _is_ready(x)]
    print(
        f"散片可播 {len(loose)} | 有 EN {sum(1 for x in loose if _has_en(x))} | "
        f"双语 {sum(1 for x in loose if _has_en(x) and _has_zh(x))}"
    )
    print(f"缺口格 {len(holes)} / {len(TOPICS) * len(LEVELS)}")
    if holes and not args.quiet:
        print("缺口:")
        for h in holes[:40]:
            print(f"  - {h}")
        if len(holes) > 40:
            print(f"  …另有 {len(holes) - 40} 格")
    return 1 if holes else 0


def _plan_candidates() -> list[dict[str, Any]]:
    plan = _load_json(PLAN)
    out: list[dict[str, Any]] = []
    for cell in plan.get("cells") or []:
        topic = COLUMN_TO_TOPIC.get(str(cell.get("column_id") or ""))
        if not topic:
            continue
        level = _norm_level(str(cell.get("level_id") or cell.get("level") or "A2"))
        for col in cell.get("collections") or []:
            bvid = str(col.get("bvid") or "").strip()
            if not bvid.startswith("BV"):
                continue
            out.append(
                {
                    "bvid": bvid,
                    "topic": topic,
                    "level": level,
                    "title_zh": str(col.get("title_zh") or "").strip(),
                    "watch_url": str(col.get("watch_url") or "").strip()
                    or f"https://www.bilibili.com/video/{bvid}",
                    "cover_url": col.get("cover_url"),
                    "pure_english": bool(col.get("pure_english", True)),
                    "notes": str(col.get("notes") or "").strip(),
                }
            )
    return out


def _make_bili_row(cand: dict[str, Any]) -> dict[str, Any]:
    bvid = cand["bvid"]
    topic = cand["topic"]
    level = cand["level"]
    title_zh = cand.get("title_zh") or ""
    title_core = TOPIC_TITLE[topic]
    title = f"{title_core} · {title_zh}" if title_zh else f"{title_core} · {bvid}"
    return {
        "id": f"loose-bili-{topic}-{bvid}",
        "title": title,
        "author": "B站英语候选",
        "skill_tag": "oral_scene",
        "topic_tags": [topic],
        "series_id": None,
        "episode": None,
        "package_id": None,
        "level": level,
        "ages": ["junior", "senior", "college", "adult"],
        "content_language": "en",
        "subtitle_langs": [],
        "en_status": "pending",
        "zh_status": "pending",
        "license_status": "cleared",
        "video_rel": None,
        "subtitle_en_rel": None,
        "subtitle_zh_rel": None,
        "cover_url": cand.get("cover_url"),
        "cover_rel": f"covers/bilibili/{bvid}.jpg",
        "youtube_id": None,
        "duration_sec": None,
        "size_bytes": None,
        "source": "ingest_video",
        "source_type": "bilibili",
        "external_id": bvid,
        "playback_kind": "resolve",
        "watch_url": cand.get("watch_url")
        or f"https://www.bilibili.com/video/{bvid}",
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": f"interest_{topic}",
        "derived_channels": ["interest", "recommend"],
        "notes": cand.get("notes")
        or "入库工具：B 站源站播放，字幕后续 attach-subs / softsub 补齐",
    }


def _pick_assignments(
    candidates: list[dict[str, Any]],
    *,
    per_cell: int,
    existing: dict[tuple[str, str], list[dict[str, Any]]],
) -> list[dict[str, Any]]:
    """Each BVID once. First cover empty topics, then thinnest topic×level cells."""
    by_bvid: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for c in candidates:
        by_bvid[c["bvid"]].append(c)

    need: dict[tuple[str, str], int] = {}
    for topic in TOPICS:
        for level in LEVELS:
            have = len(existing.get((topic, level), []))
            need[(topic, level)] = max(0, per_cell - have)

    chosen: list[dict[str, Any]] = []
    used: set[str] = set()

    def _topic_count(topic: str) -> int:
        return sum(len(existing.get((topic, lv), [])) for lv in LEVELS)

    def _commit(pick: dict[str, Any]) -> None:
        bvid = pick["bvid"]
        used.add(bvid)
        chosen.append(pick)
        key = (pick["topic"], pick["level"])
        if need[key] > 0:
            need[key] -= 1
        existing.setdefault(key, []).append({"external_id": bvid})

    # Pass 1: every topic with zero loose items gets one BV that can serve it.
    for topic in TOPICS:
        if _topic_count(topic) > 0:
            continue
        best: dict[str, Any] | None = None
        best_key: tuple[int, int, str] | None = None
        for bvid, opts in by_bvid.items():
            if bvid in used:
                continue
            topic_opts = [c for c in opts if c["topic"] == topic]
            if not topic_opts:
                continue
            # Prefer the level cell that still needs supply.
            topic_opts = sorted(
                topic_opts,
                key=lambda c: (-need[(c["topic"], c["level"])], c["level"]),
            )
            cand = topic_opts[0]
            # Fewer alternate topics → less contention.
            key = (len(opts), -need[(cand["topic"], cand["level"])], bvid)
            if best is None or key < best_key:  # type: ignore[operator]
                best = cand
                best_key = key
        if best is not None:
            _commit(best)

    # Pass 2: remaining BVs → thinnest cells among their options.
    def scarcity(bvid: str) -> tuple[int, int, str]:
        opts = by_bvid[bvid]
        best_need = max(need[(c["topic"], c["level"])] for c in opts)
        topic_floor = min(_topic_count(c["topic"]) for c in opts)
        return (-best_need, topic_floor, bvid)

    for bvid in sorted((b for b in by_bvid if b not in used), key=scarcity):
        opts = sorted(
            by_bvid[bvid],
            key=lambda c: (
                -need[(c["topic"], c["level"])],
                _topic_count(c["topic"]),
                c["topic"],
                c["level"],
            ),
        )
        pick = None
        for c in opts:
            if need[(c["topic"], c["level"])] > 0:
                pick = c
                break
        if pick is None:
            pick = min(
                opts,
                key=lambda c: (
                    _topic_count(c["topic"]),
                    len(existing.get((c["topic"], c["level"]), [])),
                    c["topic"],
                    c["level"],
                ),
            )
        _commit(pick)
    return chosen


def cmd_fill_from_plan(args: argparse.Namespace) -> int:
    cat = _load_json(CATALOG)
    tax = _load_json(TAXONOMY)
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    owned = _owned_media(items)

    # Drop previous ingest / loose-bili seeds so re-runs stay idempotent.
    kept: list[dict[str, Any]] = []
    removed = 0
    for row in items:
        src = str(row.get("source") or "")
        drop = src in {"ingest_video", "interest_loose_seed"} and str(
            row.get("source_type") or ""
        ) == "bilibili"
        if drop:
            removed += 1
            continue
        kept.append(row)

    existing_grid = _matrix(kept)
    candidates = [
        c
        for c in _plan_candidates()
        if c["bvid"] not in owned
    ]
    picks = _pick_assignments(
        candidates, per_cell=max(1, int(args.per_cell)), existing=existing_grid
    )
    seeded = [_make_bili_row(p) for p in picks]

    # Optional: also keep non-colliding pre-existing loose non-bili rows as-is (in kept).
    new_items = kept + seeded
    cat["items"] = new_items
    cat["generated_at"] = _now()
    cat["taxonomy_version"] = tax.get("version")
    _recompute_summary(cat, tax)

    by_topic = Counter(p["topic"] for p in picks)
    by_level = Counter(p["level"] for p in picks)
    print(
        f"removed_old_bili_seed={removed} seeded={len(seeded)} "
        f"total_items={len(new_items)} ready={cat['summary']['catalog_ready']}"
    )
    print("by_topic:", dict(by_topic))
    print("by_level:", dict(by_level))

    if args.dry_run:
        # Preview matrix after fill without writing.
        preview_items = new_items
        grid = _matrix(preview_items)
        print("\n[dry-run] 填后矩阵预览:")
        header = f"{'topic':<12}" + "".join(f"{lv:>6}" for lv in LEVELS)
        print(header)
        for topic in TOPICS:
            print(
                f"{topic:<12}"
                + "".join(f"{len(grid.get((topic, lv), [])):>6}" for lv in LEVELS)
            )
        return 0

    _save_json(CATALOG, cat)
    print(f"wrote {CATALOG}")
    return 0


def cmd_add(args: argparse.Namespace) -> int:
    source = str(args.source).strip().lower()
    if source not in SOURCE_TYPES:
        raise SystemExit(f"source 必须是 {sorted(SOURCE_TYPES)}")
    external_id = str(args.id).strip()
    topic = str(args.topic).strip()
    if topic not in TOPICS:
        raise SystemExit(f"topic 必须是 {list(TOPICS)}")
    level = _norm_level(args.level)
    if source == "oss" and not args.video_rel:
        raise SystemExit("oss 片源需要 --video-rel")
    if source != "oss" and not external_id:
        raise SystemExit(f"{source} 需要 --id（bvid / videoId / path hash）")

    cat = _load_json(CATALOG)
    tax = _load_json(TAXONOMY)
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    owned = _owned_media(items)
    media = str(args.video_rel or external_id).strip()
    if media in owned:
        raise SystemExit(f"媒体已被系列/课程占用，不能进兴趣/推荐：{media}")

    row_id = str(args.row_id or f"loose-{source}-{topic}-{external_id}")[:120]
    watch = str(args.watch_url or "").strip()
    if not watch and source == "bilibili":
        watch = f"https://www.bilibili.com/video/{external_id}"
    row: dict[str, Any] = {
        "id": row_id,
        "title": str(args.title or TOPIC_TITLE[topic]).strip(),
        "author": str(args.author or "AcquireEnglish").strip(),
        "skill_tag": str(args.skill or "oral_scene").strip(),
        "topic_tags": [topic],
        "level_status": "unmeasured",  # 手工/配平写入的 level 不是实测；实测后由 reclassify_catalog.py 改为 measured
        "series_id": None,
        "episode": None,
        "package_id": None,
        "level": level,
        "ages": ["junior", "senior", "college", "adult"],
        "content_language": "en",
        "subtitle_langs": [],
        "en_status": "pending",
        "zh_status": "pending",
        "license_status": str(args.license or "cleared").strip(),
        "video_rel": str(args.video_rel).strip() if args.video_rel else None,
        "subtitle_en_rel": None,
        "subtitle_zh_rel": None,
        "cover_url": args.cover_url,
        "cover_rel": f"covers/{source}/{external_id}.jpg",
        "youtube_id": external_id if source == "youtube" else None,
        "duration_sec": args.duration,
        "size_bytes": None,
        "source": "ingest_video",
        "source_type": source,
        "external_id": None if source == "oss" else external_id,
        "playback_kind": "oss" if source == "oss" else "resolve",
        "watch_url": watch or None,
        "in_reco50_catalog": False,
        "catalog_ready": True,
        "demo_only": False,
        "legacy_column_hint": f"interest_{topic}",
        "derived_channels": ["interest", "recommend"],
        "notes": str(args.notes or "入库工具手工添加").strip(),
    }

    by_id = {str(x.get("id")): i for i, x in enumerate(items)}
    if row_id in by_id:
        items[by_id[row_id]] = {**items[by_id[row_id]], **row}
        print(f"updated {row_id}")
    else:
        # Also replace same media key loose rows.
        items = [
            x
            for x in items
            if not (_is_loose(x) and _media_key(x) == media and media)
        ]
        items.append(row)
        print(f"added {row_id}")

    cat["items"] = items
    cat["generated_at"] = _now()
    _recompute_summary(cat, tax)
    if args.dry_run:
        print(json.dumps(row, ensure_ascii=False, indent=2))
        return 0
    _save_json(CATALOG, cat)
    print(f"wrote {CATALOG}")
    return 0


def _subtitle_rel(source: str, external_id: str, lang: str) -> str:
    return f"subtitles/{source}/{external_id}/{lang}.srt"


def cmd_attach_subs(args: argparse.Namespace) -> int:
    cat = _load_json(CATALOG)
    tax = _load_json(TAXONOMY)
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    row = next((x for x in items if str(x.get("id")) == args.id), None)
    if row is None:
        # allow lookup by external_id / bvid
        row = next(
            (
                x
                for x in items
                if str(x.get("external_id") or "") == args.id
                or str(x.get("id") or "").endswith(args.id)
            ),
            None,
        )
    if row is None:
        raise SystemExit(f"找不到条目：{args.id}")

    source = str(row.get("source_type") or "oss").strip().lower()
    external = str(row.get("external_id") or row.get("id") or "item").strip()
    pairs: list[tuple[Path, str]] = []

    en_path = Path(args.en).expanduser() if args.en else None
    zh_path = Path(args.zh).expanduser() if args.zh else None
    if en_path is not None:
        if not en_path.is_file():
            raise SystemExit(f"EN 字幕不存在：{en_path}")
        rel = str(args.en_rel or _subtitle_rel(source, external, "en"))
        row["subtitle_en_rel"] = rel
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        langs.add("en")
        row["subtitle_langs"] = sorted(langs)
        row["en_status"] = "ready"
        pairs.append((en_path, rel))
    if zh_path is not None:
        if not zh_path.is_file():
            raise SystemExit(f"ZH 字幕不存在：{zh_path}")
        rel = str(args.zh_rel or _subtitle_rel(source, external, "zh"))
        row["subtitle_zh_rel"] = rel
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        langs.add("zh")
        row["subtitle_langs"] = sorted(langs)
        row["zh_status"] = "ready"
        pairs.append((zh_path, rel))

    if not pairs and not args.en_rel and not args.zh_rel:
        raise SystemExit("请提供 --en/--zh 本地文件，或 --en-rel/--zh-rel 已有 OSS 路径")

    if args.en_rel and not en_path:
        row["subtitle_en_rel"] = args.en_rel
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        langs.add("en")
        row["subtitle_langs"] = sorted(langs)
        row["en_status"] = "ready"
    if args.zh_rel and not zh_path:
        row["subtitle_zh_rel"] = args.zh_rel
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        langs.add("zh")
        row["subtitle_langs"] = sorted(langs)
        row["zh_status"] = "ready"

    cat["generated_at"] = _now()
    _recompute_summary(cat, tax)
    if args.dry_run:
        print(json.dumps({k: row.get(k) for k in (
            "id", "subtitle_en_rel", "subtitle_zh_rel", "subtitle_langs",
            "en_status", "zh_status",
        )}, ensure_ascii=False, indent=2))
        return 0

    _save_json(CATALOG, cat)
    print(f"updated catalog row {row.get('id')}")

    if args.push_oss and pairs:
        sys.path.insert(0, str(REPO / "tools" / "subtitle"))
        from oss_auto_upload import upload_srt_pairs  # type: ignore

        ok, fail, errs = upload_srt_pairs(pairs, ssh_host=args.ssh_host)
        print(f"oss upload ok={ok} fail={fail}")
        for e in errs:
            print("  err:", e)
        if fail:
            return 1
    return 0


def cmd_sync_ecs(args: argparse.Namespace) -> int:
    host = args.ssh_host
    remote = "/opt/acquireenglish/services/api/data/video_classified_catalog.json"
    files = [
        (CATALOG, remote),
        (TAXONOMY, "/opt/acquireenglish/services/api/data/video_taxonomy.json"),
    ]
    for local, dest in files:
        if not local.is_file():
            print(f"skip missing {local}")
            continue
        cmd = [
            "scp",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=20",
            str(local),
            f"{host}:{dest}",
        ]
        print(" ".join(cmd))
        if args.dry_run:
            continue
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode != 0:
            print((proc.stderr or proc.stdout or "scp failed")[:500])
            return proc.returncode
        print(f"uploaded {local.name}")
    return 0


def cmd_queue_add(args: argparse.Namespace) -> int:
    QUEUE.parent.mkdir(parents=True, exist_ok=True)
    entry = {
        "queued_at": _now(),
        "source_type": args.source,
        "external_id": args.id,
        "title": args.title,
        "topic": args.topic,
        "level": _norm_level(args.level),
        "watch_url": args.watch_url,
        "notes": args.notes,
    }
    with QUEUE.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry, ensure_ascii=False) + "\n")
    print(f"queued → {QUEUE}")
    return 0


def cmd_queue_apply(args: argparse.Namespace) -> int:
    if not QUEUE.is_file():
        print("队列为空")
        return 0
    lines = [ln for ln in QUEUE.read_text(encoding="utf-8").splitlines() if ln.strip()]
    applied = 0
    for ln in lines:
        entry = json.loads(ln)
        ns = argparse.Namespace(
            source=entry["source_type"],
            id=entry["external_id"],
            title=entry.get("title"),
            topic=entry["topic"],
            level=entry.get("level") or "A2",
            watch_url=entry.get("watch_url"),
            author=None,
            skill="oral_scene",
            license="cleared",
            video_rel=None,
            cover_url=None,
            duration=None,
            row_id=None,
            notes=entry.get("notes") or "从 ingest 队列入库",
            dry_run=args.dry_run,
        )
        cmd_add(ns)
        applied += 1
    if not args.dry_run and not args.keep:
        QUEUE.write_text("", encoding="utf-8")
    print(f"applied {applied}")
    return 0


def cmd_self_check(_: argparse.Namespace) -> int:
    # matrix helpers
    assert _norm_level("zero") == "A0"
    assert _norm_level("a1") == "A1"
    fake_existing: dict[tuple[str, str], list] = defaultdict(list)
    cands = [
        {"bvid": "BV1aaa", "topic": "travel", "level": "A0", "title_zh": "t", "watch_url": ""},
        {"bvid": "BV1aaa", "topic": "travel", "level": "A1", "title_zh": "t", "watch_url": ""},
        {"bvid": "BV1bbb", "topic": "film", "level": "B1", "title_zh": "f", "watch_url": ""},
    ]
    picks = _pick_assignments(cands, per_cell=1, existing=fake_existing)
    assert len(picks) == 2
    assert {p["bvid"] for p in picks} == {"BV1aaa", "BV1bbb"}
    row = _make_bili_row(picks[0])
    assert row["source_type"] == "bilibili"
    assert row["catalog_ready"] is True
    assert _is_loose(row)
    print("self-check ok：level 映射、BV 去重分配、行结构")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="视频入库专用工具（源站播放 + OSS 字幕）"
    )
    sub = ap.add_subparsers(dest="cmd", required=True)

    g = sub.add_parser("gaps", help="打印兴趣×级别缺口矩阵")
    g.add_argument("--per-cell", type=int, default=DEFAULT_PER_CELL)
    g.add_argument("-v", "--verbose", action="store_true")
    g.add_argument("-q", "--quiet", action="store_true")
    g.set_defaults(func=cmd_gaps)

    f = sub.add_parser(
        "fill-from-plan",
        help="从 video_column_collections_plan 的 B 站候选填兴趣矩阵",
    )
    f.add_argument("--per-cell", type=int, default=DEFAULT_PER_CELL)
    f.add_argument("--dry-run", action="store_true")
    f.set_defaults(func=cmd_fill_from_plan)

    a = sub.add_parser("add", help="手工加一条散片（B站/网盘/YT/OSS）")
    a.add_argument("--source", required=True, choices=sorted(SOURCE_TYPES))
    a.add_argument("--id", required=True, help="bvid / youtube id / openlist hash")
    a.add_argument("--topic", required=True, choices=list(TOPICS))
    a.add_argument("--level", default="A2")
    a.add_argument("--title")
    a.add_argument("--author")
    a.add_argument("--skill", default="oral_scene")
    a.add_argument("--watch-url")
    a.add_argument("--video-rel", help="仅 oss")
    a.add_argument("--cover-url")
    a.add_argument("--duration", type=float, default=None)
    a.add_argument("--license", default="cleared")
    a.add_argument("--row-id")
    a.add_argument("--notes")
    a.add_argument("--dry-run", action="store_true")
    a.set_defaults(func=cmd_add)

    s = sub.add_parser("attach-subs", help="给已入库条目挂 EN/ZH 字幕")
    s.add_argument("--id", required=True, help="catalog id 或 bvid")
    s.add_argument("--en", help="本地 EN .srt")
    s.add_argument("--zh", help="本地 ZH .srt")
    s.add_argument("--en-rel", help="已有 OSS 相对路径")
    s.add_argument("--zh-rel", help="已有 OSS 相对路径")
    s.add_argument("--push-oss", action="store_true")
    s.add_argument("--ssh-host", default="acquireenglish")
    s.add_argument("--dry-run", action="store_true")
    s.set_defaults(func=cmd_attach_subs)

    q = sub.add_parser("queue-add", help="追加到入库队列（JSONL）")
    q.add_argument("--source", required=True, choices=sorted(SOURCE_TYPES))
    q.add_argument("--id", required=True)
    q.add_argument("--topic", required=True, choices=list(TOPICS))
    q.add_argument("--level", default="A2")
    q.add_argument("--title")
    q.add_argument("--watch-url")
    q.add_argument("--notes")
    q.set_defaults(func=cmd_queue_add)

    qa = sub.add_parser("queue-apply", help="把队列条目写入 catalog")
    qa.add_argument("--dry-run", action="store_true")
    qa.add_argument("--keep", action="store_true", help="应用后不清空队列")
    qa.set_defaults(func=cmd_queue_apply)

    sy = sub.add_parser("sync-ecs", help="scp catalog + taxonomy 到广州 ECS")
    sy.add_argument("--ssh-host", default="acquireenglish")
    sy.add_argument("--dry-run", action="store_true")
    sy.set_defaults(func=cmd_sync_ecs)

    sc = sub.add_parser("self-check", help="离线自检")
    sc.set_defaults(func=cmd_self_check)

    st = sub.add_parser("status", help="调用 video_pipeline_status.py")
    st.add_argument("--strict", action="store_true")
    st.add_argument("--json", action="store_true")

    def _status(ns: argparse.Namespace) -> int:
        cmd = [sys.executable, str(REPO / "tools" / "video" / "video_pipeline_status.py")]
        if ns.strict:
            cmd.append("--strict")
        if ns.json:
            cmd.append("--json")
        return subprocess.call(cmd)

    st.set_defaults(func=_status)

    sk = sub.add_parser(
        "skill-analyze",
        help="技能判别：软字幕→classify→keep/review/drop 清单（默认不补字幕/不上 OSS）",
    )
    sk.add_argument("--dry-run", action="store_true")
    sk.add_argument("--write-catalog", action="store_true")
    sk.add_argument("--limit", type=int, default=None)
    sk.add_argument("--prefer-short", action="store_true")
    sk.add_argument("--max-duration", type=float, default=None)
    sk.add_argument("--reanalyze", action="store_true")
    sk.add_argument("--include-series", action="store_true")
    sk.add_argument("--all-sources", action="store_true")
    sk.add_argument(
        "--fetch-remote",
        action="store_true",
        help="本地无字幕时才调 video-transcribe（确认前慎用）",
    )
    sk.add_argument("--allow-asr", action="store_true")
    sk.add_argument("--ids", nargs="*")
    sk.add_argument("--date", default=None)

    def _skill_analyze(ns: argparse.Namespace) -> int:
        cmd = [sys.executable, str(REPO / "tools" / "video" / "run_skill_ingest.py")]
        if ns.dry_run:
            cmd.append("--dry-run")
        if ns.write_catalog:
            cmd.append("--write-catalog")
        if ns.limit is not None:
            cmd.extend(["--limit", str(ns.limit)])
        if ns.prefer_short:
            cmd.append("--prefer-short")
        if ns.max_duration is not None:
            cmd.extend(["--max-duration", str(ns.max_duration)])
        if ns.reanalyze:
            cmd.append("--reanalyze")
        if ns.include_series:
            cmd.append("--include-series")
        if ns.all_sources:
            cmd.append("--all-sources")
        if ns.fetch_remote:
            cmd.append("--fetch-remote")
        if ns.allow_asr:
            cmd.append("--allow-asr")
        if ns.ids:
            cmd.append("--ids")
            cmd.extend(ns.ids)
        if ns.date:
            cmd.extend(["--date", ns.date])
        return subprocess.call(cmd)

    sk.set_defaults(func=_skill_analyze)

    bf = sub.add_parser(
        "backfill-subs",
        help="确认 KEEP 后：DeepSeek 互译单侧字幕 → 写 catalog → OSS 上架",
    )
    bf.add_argument("--ssh-host", default="acquireenglish-ts")
    bf.add_argument("--dry-run", action="store_true")
    bf.add_argument("--skip-translate", action="store_true")
    bf.add_argument("--skip-oss", action="store_true")
    bf.add_argument("--force", action="store_true")
    bf.add_argument("--limit", type=int, default=0)
    bf.add_argument(
        "--confirm",
        default=str(WORK / "confirm_list.json"),
        help="确认清单 JSON（bucket=KEEP）",
    )

    def _backfill_subs(ns: argparse.Namespace) -> int:
        cmd = [
            sys.executable,
            str(REPO / "tools" / "video" / "backfill_confirmed_subs.py"),
            "--ssh-host",
            ns.ssh_host,
            "--confirm",
            ns.confirm,
        ]
        if ns.dry_run:
            cmd.append("--dry-run")
        if ns.skip_translate:
            cmd.append("--skip-translate")
        if ns.skip_oss:
            cmd.append("--skip-oss")
        if ns.force:
            cmd.append("--force")
        if ns.limit:
            cmd.extend(["--limit", str(ns.limit)])
        return subprocess.call(cmd)

    bf.set_defaults(func=_backfill_subs)

    apipe = sub.add_parser(
        "auto-pipeline",
        help="确认 KEEP 后全自动：软字幕→DeepSeek→OSS→skill 再判别（无二次确认）",
    )
    apipe.add_argument("--ssh-host", default="acquireenglish-ts")
    apipe.add_argument("--dry-run", action="store_true")
    apipe.add_argument("--skip-softsub", action="store_true")
    apipe.add_argument("--skip-translate", action="store_true")
    apipe.add_argument("--skip-oss", action="store_true")
    apipe.add_argument("--skip-analyze", action="store_true")
    apipe.add_argument("--force", action="store_true")
    apipe.add_argument("--salvage-only", action="store_true")
    apipe.add_argument(
        "--confirm",
        default=str(WORK / "confirm_list.json"),
        help="确认清单 JSON（bucket=KEEP）",
    )

    def _auto_pipeline(ns: argparse.Namespace) -> int:
        cmd = [
            sys.executable,
            str(REPO / "tools" / "video" / "auto_pipeline.py"),
            "--ssh-host",
            ns.ssh_host,
            "--confirm",
            ns.confirm,
        ]
        for flag, enabled in (
            ("--dry-run", ns.dry_run),
            ("--skip-softsub", ns.skip_softsub),
            ("--skip-translate", ns.skip_translate),
            ("--skip-oss", ns.skip_oss),
            ("--skip-analyze", ns.skip_analyze),
            ("--force", ns.force),
            ("--salvage-only", ns.salvage_only),
        ):
            if enabled:
                cmd.append(flag)
        return subprocess.call(cmd)

    apipe.set_defaults(func=_auto_pipeline)
    return ap


def main(argv: list[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
