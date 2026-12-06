#!/usr/bin/env python3
"""Build taxonomy-tagged catalog from OSS inventory + existing catalogs.

Writes ``services/api/data/video_classified_catalog.json``.
Does not upload or mutate OSS.
"""

from __future__ import annotations

import json
import re
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "services" / "api" / "data"
INV = DATA / "video_oss_inventory_raw.json"
AUTH = DATA / "authorized_channel_videos.json"
DRAMA = DATA / "drama_highlights.json"
TAX = DATA / "video_taxonomy.json"
OUT = DATA / "video_classified_catalog.json"


def _load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def _derived_channels(*, series_id: str | None, package_id: str | None) -> list[str]:
    if package_id:
        return ["learn"]
    if series_id:
        return ["follow"]
    return ["interest", "recommend"]


def _auth_index(auth: dict) -> dict[str, dict]:
    out: dict[str, dict] = {}
    for row in auth.get("items") or []:
        yid = str(row.get("youtube_id") or "").strip()
        if yid:
            out[yid] = row
    return out


def _topic_from_tags(tags: list[str]) -> list[str]:
    blob = " ".join(tags).lower()
    mapping = [
        ("travel", ("travel", "trip", "airport", "hotel")),
        ("film", ("movie", "film", "tv", "drama")),
        ("gaming", ("game", "gaming", "minecraft")),
        ("campus", ("school", "campus", "student", "university")),
        ("workplace", ("work", "job", "office", "interview", "business")),
        ("tech", ("tech", "computer", "ai", "internet")),
    ]
    hits = [tid for tid, kws in mapping if any(k in blob for k in kws)]
    return hits[:3] or ["daily_life"]


def _bob_volka_items(inv: dict, auth_by_id: dict[str, dict]) -> list[dict]:
    items: list[dict] = []
    for ch, rows in (inv.get("channel_items") or {}).items():
        for row in rows:
            yid = row["youtube_id"]
            meta = auth_by_id.get(yid) or {}
            title = str(meta.get("title") or f"{ch}:{yid}")
            level = str(meta.get("level") or "A2")
            tags = [str(t) for t in (meta.get("tags") or [])]
            skill = "oral_scene"
            topics = _topic_from_tags(tags)
            en = bool(row.get("has_en_srt"))
            zh = bool(row.get("has_zh_srt"))
            langs = [x for x, ok in (("en", en), ("zh", zh)) if ok]
            license_status = str(meta.get("license_status") or "cleared")
            # V1.1: catalog_ready = mp4 + cleared；字幕不作门禁
            catalog_ready = bool(row.get("video_rel")) and license_status == "cleared"
            in_reco50 = yid in auth_by_id
            items.append(
                {
                    "id": str(meta.get("id") or f"oss-{ch}-{yid}"),
                    "title": title,
                    "author": str(meta.get("author") or ""),
                    "skill_tag": skill,
                    "topic_tags": topics,
                    "series_id": ch,
                    "episode": None,
                    "package_id": None,
                    "level": level,
                    "ages": ["junior", "senior", "college", "adult"],
                    "subtitle_langs": langs,
                    "en_status": "ready" if en else "missing",
                    "zh_status": "ready" if zh else ("pending" if en else "missing"),
                    "license_status": license_status,
                    "video_rel": row.get("video_rel"),
                    "subtitle_en_rel": row.get("subtitle_en_rel"),
                    "subtitle_zh_rel": row.get("subtitle_zh_rel"),
                    "cover_url": meta.get("cover_url"),
                    "youtube_id": yid,
                    "youtube_watch_url": meta.get("youtube_watch_url"),
                    "duration_sec": meta.get("duration_sec"),
                    "size_bytes": row.get("size_bytes"),
                    "source": "oss+authorized" if in_reco50 else "oss_only",
                    "in_reco50_catalog": in_reco50,
                    "catalog_ready": catalog_ready,
                    "legacy_column_hint": None,
                    "derived_channels": _derived_channels(series_id=ch, package_id=None),
                    "notes": (
                        "已在 authorized_channel_videos reco50"
                        if in_reco50
                        else "OSS 有片且 cleared，尚未进 reco50 首页精选"
                    ),
                }
            )
    return items


def _drama_items(drama: dict, inv: dict) -> list[dict]:
    size_by_rel = {x["rel"]: x["size"] for x in inv.get("video_files") or []}
    items: list[dict] = []
    for clip in drama.get("clips") or []:
        series = str(clip.get("series_slug") or "desperate-housewives")
        video_rel = clip.get("video_rel")
        en_rel = clip.get("subtitle_en_rel")
        zh_rel = clip.get("subtitle_zh_rel")
        langs = [x for x, rel in (("en", en_rel), ("zh", zh_rel)) if rel]
        items.append(
            {
                "id": f"drama-{clip.get('clip_id')}",
                "title": clip.get("title"),
                "author": "Desperate Housewives",
                "skill_tag": "story_retell",
                "topic_tags": ["film"],
                "series_id": series,
                "episode": clip.get("episode"),
                "package_id": None,
                "level": "B1",
                "ages": ["senior", "college", "adult"],
                "subtitle_langs": langs,
                "en_status": "ready" if en_rel else "missing",
                "zh_status": "ready" if zh_rel else "pending",
                "license_status": "cleared",
                "video_rel": video_rel,
                "subtitle_en_rel": en_rel,
                "subtitle_zh_rel": zh_rel,
                "cover_url": None,
                "youtube_id": None,
                "duration_sec": None,
                "size_bytes": size_by_rel.get(video_rel),
                "source": "drama_highlights",
                "in_reco50_catalog": False,
                "catalog_ready": bool(video_rel),
                "legacy_column_hint": None,
                "derived_channels": _derived_channels(series_id=series, package_id=None),
                "notes": "系列高光，进追更新而非兴趣/推荐；字幕可后补",
                "tags": clip.get("tags") or [],
            }
        )
    return items


def _series_from_path(rel: str) -> tuple[str | None, str | None, str | None]:
    """Return (series_id, episode_label, package_id)."""
    if rel.startswith("reading/see_talk/"):
        m = re.search(r"see_talk/(\d+)/", rel)
        ep = int(m.group(1)) if m else None
        # Sequential curriculum under reading/ → 英语学习 package
        return "see_talk", str(ep) if ep is not None else None, "see_talk"
    if rel.startswith("reading/walk/"):
        name = Path(rel).stem
        return "walk", name, "walk"
    if rel.startswith("course/minecraft-easy-english/"):
        parts = rel.split("/")
        ep = parts[2] if len(parts) > 2 else None
        return "minecraft-easy-english", ep, "minecraft-easy-english"
    if rel.startswith("misc/word_clips/teach_") or rel.endswith("mvp_sample.mp4"):
        return None, None, None
    return None, None, None


def _misc_and_reading(inv: dict, covered_rels: set[str]) -> list[dict]:
    items: list[dict] = []
    for vf in inv.get("video_files") or []:
        rel = vf["rel"]
        if rel in covered_rels:
            continue
        if rel.startswith("misc/word_clips/samples/"):
            continue  # handled via channel_items
        if "desperate-housewives" in rel:
            continue  # drama catalog
        series_id, episode, package_id = _series_from_path(rel)
        is_demo = (
            rel.startswith("misc/word_clips/teach_")
            or rel.endswith("mvp_sample.mp4")
            or (vf.get("size") or 0) < 200_000
        )
        if series_id == "see_talk":
            # 2026-12-06 owner 确认授权通过，review → cleared。
            skill, topics, license_status = "oral_scene", ["daily_life"], "cleared"
            title = f"See & Talk #{episode}"
            notes = "授权已 cleared；缺字幕可后补 ASR，不进硬门禁"
        elif series_id == "walk":
            skill, topics, license_status = "listening_explain", ["daily_life"], "cleared"
            title = f"Walk {episode}"
            notes = "授权已 cleared；缺字幕可后补"
        elif series_id == "minecraft-easy-english":
            skill, topics, license_status = "oral_scene", ["gaming"], "cleared"
            title = f"Minecraft Easy English ep{episode}"
            notes = "授权已 cleared；package → 英语学习"
        elif is_demo:
            skill, topics, license_status = "chunks", ["daily_life"], "cleared"
            title = Path(rel).stem
            notes = "演示/占位小片：授权 cleared，但不进正式播放流与派生频道"
            series_id = None
            package_id = None
        else:
            skill, topics, license_status = "listening_explain", ["daily_life"], "review"
            title = Path(rel).stem
            notes = "未归类 OSS 视频，需人工补标"

        items.append(
            {
                "id": f"oss-{rel.replace('/', '-').replace('.mp4', '')}",
                "title": title,
                "author": "",
                "skill_tag": skill,
                "topic_tags": topics,
                "series_id": series_id,
                "episode": episode,
                "package_id": package_id,
                "level": "A2",
                "ages": ["junior", "senior", "college", "adult"],
                "subtitle_langs": [],
                "zh_status": "missing",
                "license_status": license_status,
                "video_rel": rel,
                "subtitle_en_rel": None,
                "subtitle_zh_rel": None,
                "cover_url": None,
                "youtube_id": None,
                "duration_sec": None,
                "size_bytes": vf.get("size"),
                "source": "oss_inventory",
                "in_reco50_catalog": False,
                "catalog_ready": bool(rel) and license_status == "cleared" and not is_demo,
                "demo_only": is_demo,
                "legacy_column_hint": None,
                "derived_channels": (
                    [] if is_demo else _derived_channels(
                        series_id=series_id, package_id=package_id
                    )
                ),
                "notes": notes,
            }
        )
    return items


def _srt_only_packages(inv: dict) -> list[dict]:
    out: list[dict] = []
    for series, counts in (inv.get("srt_only_course_series") or {}).items():
        slug = series.split("/", 1)[-1]
        out.append(
            {
                "id": f"package-{slug}",
                "title": slug,
                "skill_tag": "shadowing" if "ipa" in slug or "phonics" in slug else "oral_scene",
                "topic_tags": ["campus"] if "phonics" in slug else ["daily_life"],
                "series_id": None,
                "episode": None,
                "package_id": slug,
                "level": "A1" if "phonics" in slug else "A2",
                "ages": ["junior", "senior", "college", "adult"],
                "subtitle_langs": ["en", "zh"] if counts.get("zh_srt") else ["en"],
                "zh_status": "ready" if counts.get("zh_srt") else "pending",
                "license_status": "review",
                "video_rel": None,
                "subtitle_en_rel": f"course/{slug}/*/en.srt",
                "subtitle_zh_rel": f"course/{slug}/*/zh.srt",
                "media_status": "srt_only",
                "lesson_count_en": counts.get("en_srt", 0),
                "lesson_count_zh": counts.get("zh_srt", 0),
                "source": "oss_inventory",
                "catalog_ready": False,
                "derived_channels": ["learn"],
                "notes": "双语字幕已在 OSS，视频/音频本体未按本清单计为 mp4；挂英语学习包",
            }
        )
    return out


def main() -> int:
    inv = _load(INV)
    auth = _load(AUTH)
    drama = _load(DRAMA)
    tax = _load(TAX)
    auth_by_id = _auth_index(auth)

    items = _bob_volka_items(inv, auth_by_id)
    items.extend(_drama_items(drama, inv))
    covered = {
        r
        for r in (
            *(i.get("video_rel") for i in items),
        )
        if r
    }
    # also cover bob/volka via channel paths already
    items.extend(_misc_and_reading(inv, covered))
    packages = _srt_only_packages(inv)

    # dedupe by video_rel / id
    seen: set[str] = set()
    deduped: list[dict] = []
    for it in items:
        key = it.get("video_rel") or it["id"]
        if key in seen:
            continue
        seen.add(key)
        deduped.append(it)

    by_series = Counter(i.get("series_id") or "(none)" for i in deduped)
    by_skill = Counter(i.get("skill_tag") for i in deduped)
    for item in deduped:
        # 统一片源模型：本脚本扫的是 OSS，故 source_type=oss、playback_kind=oss。
        item.setdefault("source_type", "oss")
        item.setdefault("playback_kind", "oss")
        item.setdefault("external_id", item.get("youtube_id") or None)
        rel = str(item.get("video_rel") or "")
        if not rel.startswith("covers/") and item.get("cover_rel") is None:
            item["cover_rel"] = None
    by_ready = Counter(bool(i.get("catalog_ready")) for i in deduped)
    by_zh = Counter(i.get("zh_status") for i in deduped)
    by_derived = Counter(
        ch for i in deduped for ch in (i.get("derived_channels") or [])
    )

    payload = {
        "version": 1,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "taxonomy_version": tax.get("version"),
        "oss_scanned_at": inv.get("scanned_at"),
        "oss_bucket": inv.get("bucket"),
        "policy": {
            "ingest_writes": [
                "skill_tag",
                "topic_tags",
                "series_id",
                "episode",
                "package_id",
                "level",
                "ages",
                "subtitle_langs",
                "license_status",
            ],
            "no_column_id_primary_key": True,
            "subtitle_policy": {
                "hard_gate": False,
                "catalog_ready": "mp4_and_license_cleared",
                "note": "字幕可自生成；缺 EN/ZH 不阻塞入库与 catalog_ready",
            },
        },
        "summary": {
            "video_items": len(deduped),
            "catalog_ready": by_ready[True],
            "not_ready": by_ready[False],
            "by_series": dict(by_series),
            "by_skill_tag": dict(by_skill),
            "by_zh_status": dict(by_zh),
            "by_derived_channel": dict(by_derived),
            "by_source_type": dict(Counter(i.get("source_type") for i in deduped)),
            "srt_only_packages": len(packages),
            "oss_mp4_total": len(inv.get("video_files") or []),
            "reco50_authorized": len(auth.get("items") or []),
        },
        "items": sorted(
            deduped,
            key=lambda x: (
                x.get("series_id") or "",
                str(x.get("episode") or ""),
                x.get("id") or "",
            ),
        ),
        "srt_only_packages": packages,
    }
    OUT.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"wrote {OUT} items={len(deduped)} ready={by_ready[True]} "
        f"packages={len(packages)}"
    )
    print("by_series", dict(by_series))
    print("by_derived", dict(by_derived))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
