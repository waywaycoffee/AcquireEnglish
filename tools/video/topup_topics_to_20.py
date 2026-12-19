#!/usr/bin/env python3
"""Top up interest topics to ~20 KEEP items each (spoken-EN Bilibili).

Run search on ECS (has bilibili_search + cookie), then add locally via ingest_video.
Target: ≥20 per topic (not per CEFR cell); when filling, prefer thin levels (≥2–3/level).
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
CONFIRM = REPO / "tools" / "video" / ".work" / "ingest" / "confirm_list.json"
WORK = REPO / "tools" / "video" / ".work" / "ingest"
INGEST = REPO / "tools" / "video" / "ingest_video.py"

TOPICS = ("travel", "film", "gaming", "campus", "workplace", "tech", "daily_life")
LEVELS = ("A0", "A1", "A2", "B1", "B2", "C1")
TARGET = 20

QUERIES: dict[str, list[str]] = {
    "travel": [
        "airport English conversation practice",
        "hotel English dialogue role play",
        "travel English sightseeing conversation",
        "customs immigration English dialogue",
        "asking for directions English travel",
        "Travel English for beginners dialogue",
        "airport check-in English conversation",
        "booking a hotel English roleplay",
    ],
    "film": [
        "Friends English shadowing practice",
        "movie clip English learning dialogue",
        "learn English with TV series clips",
        "BBC English talking about films",
        "shadowing English movie scenes",
        "sitcom English listening practice short",
        "film review English speaking practice",
    ],
    "campus": [
        "campus English conversation university",
        "classroom English dialogue students",
        "school life English listening practice",
        "university dorm English conversation",
        "asking teacher English conversation",
        "phonics English pronunciation practice short",
        "campus interview English speaking",
    ],
    "workplace": [
        "business English meeting conversation",
        "office English dialogue practice",
        "job interview English speaking practice",
        "telephone English business conversation",
        "BEC business English listening short",
        "workplace small talk English",
        "presentation English speaking practice",
    ],
    "tech": [
        "TED-Ed science English short",
        "Crash Course science English",
        "SciShow Kids English learning",
        "tech review English explanation",
        "how things work English explainer",
        "AI explained English TED-Ed",
        "science news English listening",
    ],
    "daily_life": [
        "daily English conversation routine",
        "Easy English Talk shadowing",
        "everyday English dialogue practice",
        "vlog English daily life listening",
        "Collins English conversation practice",
        "Effortless English listening short",
        "basic English conversation for daily life",
    ],
}

REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话解说|"
    r"MMD|音MAD|手书|翻唱纯享|无字幕游戏录屏仅BGM)",
    re.I,
)
EN_HINT = re.compile(
    r"(english|shadowing|conversation|dialogue|listening|speaking|"
    r"learn english|TED|Crash Course|SciShow|BBC|"
    r"英语|英文|影子跟读|口语|听力|双语)",
    re.I,
)


def load_keep_and_used() -> tuple[set[str], set[str], Counter, Counter]:
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    keep_ids: set[str] = set()
    if CONFIRM.is_file():
        cj = json.loads(CONFIRM.read_text(encoding="utf-8"))
        keep_ids = {
            str(x.get("id"))
            for x in (cj.get("items") or [])
            if x.get("bucket") == "KEEP" and x.get("id")
        }
    used = {
        str(x.get("external_id") or "").strip()
        for x in (cat.get("items") or [])
        if isinstance(x, dict) and x.get("external_id")
    }
    by_t: Counter = Counter()
    by_tl: Counter = Counter()
    for row in cat.get("items") or []:
        if keep_ids and row.get("id") not in keep_ids:
            continue
        if not keep_ids:
            if row.get("series_id") or row.get("package_id"):
                continue
            if "interest" not in (row.get("derived_channels") or []):
                continue
        topics = [t for t in (row.get("topic_tags") or []) if t in TOPICS]
        lv = str(row.get("level") or "")
        for t in topics:
            by_t[t] += 1
            by_tl[(t, lv)] += 1
    return keep_ids, used, by_t, by_tl


def pick_level(topic: str, by_tl: Counter) -> str:
    # 占位等级：按缺口配平选的，不是实测；入库(level_status=unmeasured)后必须用
    # measure_catalog_subs.py + reclassify_catalog.py 按真实字幕重测。
    # Prefer levels with fewest items for this topic
    ranked = sorted(LEVELS, key=lambda lv: (by_tl[(topic, lv)], LEVELS.index(lv)))
    return ranked[0]


def write_ecs_search_script(topics_need: dict[str, int]) -> Path:
    path = WORK / "ecs_topup_search.py"
    WORK.mkdir(parents=True, exist_ok=True)
    # embed queries for needed topics only
    qmap = {t: QUERIES[t] for t in topics_need if t in QUERIES}
    path.write_text(
        f'''#!/usr/bin/env python3
import asyncio, json, os, re, sys
from pathlib import Path
API = Path("/opt/acquireenglish/services/api")
os.chdir(API); sys.path.insert(0, str(API))
from app.bilibili_search import search_bilibili_videos
import httpx
QUERIES = {json.dumps(qmap, ensure_ascii=False)}
NEED = {json.dumps(topics_need, ensure_ascii=False)}
USED = set(json.loads(Path("/tmp/ae_used_bvids.json").read_text()))
REJECT = re.compile(r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话|MMD|音MAD)", re.I)
EN_HINT = re.compile(r"(english|shadowing|conversation|dialogue|listening|speaking|learn english|TED|Crash Course|SciShow|BBC|英语|英文|影子跟读|口语|听力|双语)", re.I)
OUT = Path("/tmp/topic_topup_candidates.json")

def fields(item):
    if isinstance(item, dict):
        return {{"bvid": str(item.get("bvid") or item.get("external_id") or "").strip(),
                "title": str(item.get("title") or ""),
                "author": item.get("author") or item.get("owner_name"),
                "duration": item.get("duration") or item.get("duration_sec")}}
    return {{"bvid": str(getattr(item, "bvid", "") or getattr(item, "external_id", "") or "").strip(),
            "title": str(getattr(item, "title", "") or ""),
            "author": getattr(item, "author", None),
            "duration": getattr(item, "duration", None)}}

async def main():
    out = []
    seen = set(USED)
    async with httpx.AsyncClient(timeout=40.0, follow_redirects=True) as client:
        for topic, queries in QUERIES.items():
            need = int(NEED.get(topic) or 0) + 8  # oversample
            got = 0
            for q in queries:
                if got >= need:
                    break
                try:
                    hits = await search_bilibili_videos(q, limit=12)
                except Exception as exc:
                    print(f"search fail {{topic}} {{q}}: {{exc}}", flush=True)
                    continue
                for item in hits or []:
                    h = fields(item)
                    bvid = h["bvid"]
                    title = h["title"] or ""
                    if not bvid.startswith("BV") or bvid in seen:
                        continue
                    if REJECT.search(title):
                        continue
                    if not EN_HINT.search(title):
                        continue
                    try:
                        r = await client.get("https://api.bilibili.com/x/web-interface/view", params={{"bvid": bvid}})
                        data = (r.json() or {{}}).get("data") or {{}}
                    except Exception:
                        continue
                    pages = data.get("pages") or []
                    dur = int(data.get("duration") or 0)
                    if len(pages) > 12:
                        continue
                    if dur and (dur < 45 or dur > 3600 * 3):
                        continue
                    seen.add(bvid)
                    out.append({{
                        "bvid": bvid,
                        "title": data.get("title") or title,
                        "author": ((data.get("owner") or {{}}).get("name") or h.get("author") or ""),
                        "duration_sec": dur,
                        "pages": len(pages),
                        "topic": topic,
                        "cover_url": data.get("pic"),
                    }})
                    got += 1
                    print(f"cand {{topic}} {{bvid}} {{(data.get('title') or title)[:60]}}", flush=True)
                    if got >= need:
                        break
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\\n", encoding="utf-8")
    print(f"wrote {{len(out)}} → {{OUT}}")

asyncio.run(main())
''',
        encoding="utf-8",
    )
    # fix shebang typo in this file header - the generated script is fine
    return path


def add_rows(picks: list[dict], by_tl: Counter) -> list[dict]:
    added = []
    for p in picks:
        topic = p["topic"]
        level = pick_level(topic, by_tl)
        by_tl[(topic, level)] += 1
        title = str(p.get("title") or "")[:180]
        cmd = [
            sys.executable,
            str(INGEST),
            "add",
            "--source",
            "bilibili",
            "--id",
            p["bvid"],
            "--topic",
            topic,
            "--level",
            level,
            "--title",
            title,
            "--author",
            str(p.get("author") or "Bilibili"),
            "--notes",
            "topic top-up to ≥20; spoken-EN bili search; softsub later",
        ]
        if p.get("duration_sec"):
            cmd.extend(["--duration", str(int(p["duration_sec"]))])
        if p.get("cover_url"):
            cmd.extend(["--cover-url", str(p["cover_url"])])
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode != 0:
            print("ADD FAIL", p["bvid"], (proc.stderr or proc.stdout)[:300])
            by_tl[(topic, level)] -= 1
            continue
        print(proc.stdout.strip())
        row_id = f"loose-bilibili-{topic}-{p['bvid']}"
        # ingest uses loose-{source}-{topic}-{id}
        row_id = f"loose-bilibili-{topic}-{p['bvid']}"
        added.append({**p, "level": level, "row_id": f"loose-bilibili-{topic}-{p['bvid']}"})
    return added


def promote_confirm(added: list[dict]) -> None:
    if not CONFIRM.is_file() or not added:
        return
    cj = json.loads(CONFIRM.read_text(encoding="utf-8"))
    items = cj.get("items") or []
    existing = {x.get("id") for x in items}
    for a in added:
        rid = f"loose-bilibili-{a['topic']}-{a['bvid']}"
        # actual id from ingest_video: loose-{source}-{topic}-{external}
        rid = f"loose-bilibili-{a['topic']}-{a['bvid']}"
        # wait - source is bilibili so id is loose-bilibili-{topic}-{bvid}
        # Looking at code: row_id = f"loose-{source}-{topic}-{external_id}"
        # source=bilibili → loose-bilibili-travel-BVxxx
        rid = f"loose-bilibili-{a['topic']}-{a['bvid']}"
        if rid in existing:
            continue
        items.append(
            {
                "id": rid,
                "title": a.get("title"),
                "topic": a["topic"],
                "level": a["level"],
                "bvid": a["bvid"],
                "bucket": "KEEP",
                "softsub": "missing",
                "spoken_english": "spoken_en",
                "source": "bilibili",
                "playability": "ready",
                "reason": "auto top-up to ≥20 per topic (user request)",
                "confirm_note": "auto-added; no second confirm required for KEEP expansion",
            }
        )
        existing.add(rid)
    cj["items"] = items
    cj["counts"] = {
        "KEEP": sum(1 for x in items if x.get("bucket") == "KEEP"),
        "REVIEW": 0,
        "DROP": 0,
        "DROPPED": sum(1 for x in items if x.get("bucket") == "DROPPED"),
    }
    CONFIRM.write_text(json.dumps(cj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ssh-host", default="acquireenglish-ts")
    ap.add_argument("--target", type=int, default=TARGET)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--search-only", action="store_true")
    ap.add_argument("--add-from", type=Path, default=None)
    args = ap.parse_args()

    keep_ids, used, by_t, by_tl = load_keep_and_used()
    print("BEFORE", dict(by_t))
    need = {t: max(0, args.target - by_t[t]) for t in TOPICS if t != "gaming"}
    need = {t: n for t, n in need.items() if n > 0}
    print("NEED", need)
    if not need and not args.add_from:
        print("all topics ≥ target")
        return 0

    if args.add_from:
        cands = json.loads(args.add_from.read_text(encoding="utf-8"))
    else:
        used_path = WORK / "ae_used_bvids.json"
        used_path.write_text(json.dumps(sorted(used)), encoding="utf-8")
        script = write_ecs_search_script(need)
        subprocess.run(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                "-o",
                "ConnectTimeout=25",
                str(used_path),
                str(script),
                f"{args.ssh_host}:/tmp/",
            ],
            check=True,
        )
        proc = subprocess.run(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                "-o",
                "ConnectTimeout=25",
                args.ssh_host,
                f"cd /opt/acquireenglish/services/api && .venv/bin/python /tmp/{script.name}",
            ],
            capture_output=True,
            text=True,
            timeout=900,
        )
        print(proc.stdout[-3000:] if proc.stdout else "")
        if proc.returncode != 0:
            print(proc.stderr[-800:] if proc.stderr else "", file=sys.stderr)
            return proc.returncode
        raw = subprocess.check_output(
            [
                "ssh",
                "-o",
                "BatchMode=yes",
                args.ssh_host,
                "cat /tmp/topic_topup_candidates.json",
            ],
            text=True,
        )
        cands = json.loads(raw)
        (WORK / "topic_topup_candidates.json").write_text(
            json.dumps(cands, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    # select per topic
    picks: list[dict] = []
    by_topic_cands: dict[str, list] = defaultdict(list)
    for c in cands:
        if c.get("bvid") in used:
            continue
        by_topic_cands[c["topic"]].append(c)
    for topic, n in need.items():
        chosen = by_topic_cands.get(topic, [])[:n]
        picks.extend(chosen)
        print(f"pick {topic}: {len(chosen)}/{n} available={len(by_topic_cands.get(topic, []))}")

    if args.dry_run or args.search_only:
        print(json.dumps(picks, ensure_ascii=False, indent=2)[:2000])
        return 0

    added = add_rows(picks, by_tl)
    promote_confirm(added)
    (WORK / "topic_topup_added.json").write_text(
        json.dumps(added, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    keep_ids2, used2, by_t2, by_tl2 = load_keep_and_used()
    # recount including newly added (they are in catalog; promote_confirm added KEEP)
    print("AFTER", dict(by_t2))
    print("ADDED", len(added))
    gaps = {t: max(0, args.target - by_t2[t]) for t in TOPICS}
    print("REMAINING_GAPS", {k: v for k, v in gaps.items() if v})
    return 0


if __name__ == "__main__":
    # fix accidental shebang typo if present
    raise SystemExit(main())
