#!/usr/bin/env python3
"""Execute audit DROP/REPLACE: purge weak KEEP, add better spoken-EN Bilibili, keep topics ≥20."""
from __future__ import annotations

import json
import re
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
CONFIRM = REPO / "tools" / "video" / ".work" / "ingest" / "confirm_list.json"
SCORECARD = REPO / "tools" / "video" / "out" / "video_audit_scorecard.json"
WORK = REPO / "tools" / "video" / ".work" / "ingest"
OUT = REPO / "tools" / "video" / "out"
INGEST = REPO / "tools" / "video" / "ingest_video.py"
HOST = "acquireenglish-ts"

TOPICS = ("travel", "film", "gaming", "campus", "workplace", "tech", "daily_life")
TARGET = 20
MAP = {
    "interest_travel": "travel",
    "interest_drama": "film",
    "interest_film": "film",
    "interest_games": "gaming",
    "interest_game": "gaming",
    "interest_gaming": "gaming",
    "interest_campus": "campus",
    "interest_business": "workplace",
    "interest_work": "workplace",
    "interest_workplace": "workplace",
    "interest_tech": "tech",
    "interest_daily": "daily_life",
    "interest_daily_life": "daily_life",
}

QUERIES = {
    "travel": [
        "airport English conversation short",
        "hotel check-in English dialogue",
        "travel English role play beginners",
        "asking directions English conversation",
        "customs English dialogue practice",
    ],
    "film": [
        "movie scene English shadowing short",
        "Friends English dialogue practice short",
        "learn English with movie clips bilingual",
        "film vocabulary English speaking",
        "TV series English listening short clip",
    ],
    "campus": [
        "campus English conversation short",
        "classroom English dialogue practice",
        "university life English listening",
        "school English conversation beginners",
    ],
    "workplace": [
        "job interview English conversation short",
        "office English dialogue practice",
        "business meeting English speaking short",
        "workplace English small talk dialogue",
        "telephone English business short",
    ],
    "tech": [
        "TED-Ed science English short",
        "Crash Course English explained short",
        "tech explained English listening",
        "AI explained English TED short",
        "SciShow English learning short",
    ],
    "daily_life": [
        "daily English conversation short dialogue",
        "everyday English speaking practice short",
        "morning routine English conversation",
        "shopping English dialogue practice",
        "Easy English conversation daily life short",
    ],
    "gaming": [
        "learn English with games dialogue short",
        "gaming English vocabulary conversation",
        "Minecraft English lesson short bilingual",
    ],
}

REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话解说|"
    r"MMD|音MAD|全集|365集|200集|1-\d{3}|Dictation\s*1-|"
    r"unlock\s*all|cheat\s*engine|mod\s*menu)",
    re.I,
)
EN_HINT = re.compile(
    r"(english|shadowing|conversation|dialogue|listening|speaking|"
    r"learn english|TED|Crash Course|SciShow|BBC|"
    r"英语|英文|影子跟读|口语|听力|双语)",
    re.I,
)


def primary_topic(row: dict) -> str | None:
    hint = MAP.get(str(row.get("legacy_column_hint") or ""))
    if hint:
        return hint
    tags = row.get("topic_tags") or []
    for t in tags:
        if t in TOPICS:
            return t
    return None


def write_search_script(need: dict[str, int]) -> Path:
    qmap = {t: QUERIES[t] for t in need if t in QUERIES and need[t] > 0}
    path = WORK / "ecs_audit_replace_search.py"
    cfg = {
        "queries": qmap,
        "need": need,
    }
    (WORK / "ecs_audit_replace_cfg.json").write_text(
        json.dumps(cfg, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    path.write_text(
        '''#!/usr/bin/env python3
import asyncio, json, os, re, sys
from pathlib import Path
API = Path("/opt/acquireenglish/services/api")
os.chdir(API); sys.path.insert(0, str(API))
from app.bilibili_search import search_bilibili_videos
import httpx
CFG = json.loads(Path("/tmp/ecs_audit_replace_cfg.json").read_text())
QUERIES = CFG["queries"]
NEED = CFG["need"]
USED = set(json.loads(Path("/tmp/ae_used_bvids.json").read_text()))
REJECT = re.compile(
    r"(中文解说|纯中文|汉语讲解|国语解说|中文实况|中文配音|普通话|MMD|音MAD|"
    r"全集|365集|200集|1-\\d{3}|Dictation\\s*1-|unlock\\s*all|cheat\\s*engine)",
    re.I,
)
EN_HINT = re.compile(
    r"(english|shadowing|conversation|dialogue|listening|speaking|"
    r"learn english|TED|Crash Course|SciShow|BBC|英语|英文|影子跟读|口语|听力|双语)",
    re.I,
)
OUT = Path("/tmp/audit_replace_candidates.json")

def fields(item):
    if isinstance(item, dict):
        return {
            "bvid": str(item.get("bvid") or item.get("external_id") or "").strip(),
            "title": str(item.get("title") or ""),
            "author": item.get("author") or item.get("owner_name"),
        }
    return {
        "bvid": str(getattr(item, "bvid", "") or "").strip(),
        "title": str(getattr(item, "title", "") or ""),
        "author": getattr(item, "author", None),
    }

async def main():
    out = []
    seen = set(USED)
    async with httpx.AsyncClient(timeout=40.0, follow_redirects=True) as client:
        for topic, queries in QUERIES.items():
            need = int(NEED.get(topic) or 0) + 10
            got = 0
            for q in queries:
                if got >= need:
                    break
                try:
                    hits = await search_bilibili_videos(q, limit=15)
                except Exception as exc:
                    print(f"search fail {topic} {q}: {exc}", flush=True)
                    continue
                for item in hits or []:
                    h = fields(item)
                    bvid = h["bvid"]
                    title = h["title"] or ""
                    if not bvid.startswith("BV") or bvid in seen:
                        continue
                    if REJECT.search(title) or not EN_HINT.search(title):
                        continue
                    try:
                        r = await client.get(
                            "https://api.bilibili.com/x/web-interface/view",
                            params={"bvid": bvid},
                        )
                        data = (r.json() or {}).get("data") or {}
                    except Exception:
                        continue
                    pages = data.get("pages") or []
                    dur = int(data.get("duration") or 0)
                    if len(pages) > 8:
                        continue
                    if dur and (dur < 90 or dur > 5400):
                        continue
                    seen.add(bvid)
                    out.append({
                        "bvid": bvid,
                        "title": data.get("title") or title,
                        "author": ((data.get("owner") or {}).get("name") or h.get("author") or ""),
                        "duration_sec": dur,
                        "pages": len(pages),
                        "topic": topic,
                        "cover_url": data.get("pic"),
                    })
                    got += 1
                    print(f"cand {topic} {bvid} dur={dur} {(data.get('title') or title)[:55]}", flush=True)
                    if got >= need:
                        break
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\\n", encoding="utf-8")
    print(f"wrote {len(out)} → {OUT}")

asyncio.run(main())
''',
        encoding="utf-8",
    )
    return path


def refresh_final_list(keep_ids: set[str], cat: dict) -> None:
    MAP_LOCAL = MAP
    by_topic: dict[str, list[dict]] = defaultdict(list)
    for row in cat.get("items") or []:
        if row.get("id") not in keep_ids:
            continue
        topic = primary_topic(row) or "unknown"
        by_topic[topic].append(row)
    lines = [
        "# Final playable list (interest KEEP after audit swaps)",
        "",
        f"- Generated: {datetime.now(timezone.utc).isoformat()}",
        f"- KEEP count: {len(keep_ids)}",
        "",
    ]
    for topic in list(TOPICS) + ["unknown"]:
        rows = by_topic.get(topic) or []
        if not rows:
            continue
        lines.append(f"## {topic} ({len(rows)})")
        lines.append("")
        for r in sorted(rows, key=lambda x: (str(x.get("level") or ""), str(x.get("title") or ""))):
            title = (r.get("title") or "")[:70]
            lv = r.get("level") or "?"
            langs = ",".join(r.get("subtitle_langs") or []) or "-"
            lines.append(f"- [{lv}] {title} (`{r.get('id')}`) subs={langs}")
        lines.append("")
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "final_playable_list.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    # also confirm_list_keep mirror
    cj = json.loads(CONFIRM.read_text(encoding="utf-8"))
    keep_items = [x for x in (cj.get("items") or []) if x.get("bucket") == "KEEP"]
    (OUT / "confirm_list_keep.json").write_text(
        json.dumps({"counts": {"KEEP": len(keep_items)}, "items": keep_items}, ensure_ascii=False, indent=2)
        + "\n",
        encoding="utf-8",
    )


def main() -> int:
    sc = json.loads(SCORECARD.read_text(encoding="utf-8"))
    items = sc.get("items") or []
    drop_ids = {x["id"] for x in items if x.get("decision") == "DROP"}
    replace_ids = {x["id"] for x in items if x.get("decision") == "REPLACE"}
    keep_ids_scored = {x["id"] for x in items if x.get("decision") == "KEEP"}

    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    cj = json.loads(CONFIRM.read_text(encoding="utf-8"))

    # 1) mark DROP / REPLACE on confirm
    for it in cj.get("items") or []:
        iid = it.get("id")
        if iid in drop_ids:
            it["bucket"] = "DROPPED"
            it["confirm_note"] = "audit DROP: " + ",".join(
                next(
                    (x["reasons"]["decision_flags"] for x in items if x["id"] == iid),
                    [],
                )
            )
        elif iid in replace_ids:
            it["bucket"] = "DROPPED"
            it["confirm_note"] = "audit REPLACE removed: " + ",".join(
                next(
                    (x["reasons"]["decision_flags"] for x in items if x["id"] == iid),
                    [],
                )
            )

    keep_now = {x["id"] for x in cj["items"] if x.get("bucket") == "KEEP"}
    # recount by topic among remaining KEEP present in catalog
    by_t: Counter = Counter()
    by_tl: Counter = Counter()
    for row in cat["items"]:
        if row.get("id") not in keep_now:
            continue
        topic = primary_topic(row)
        if not topic:
            continue
        by_t[topic] += 1
        by_tl[(topic, str(row.get("level") or "A1"))] += 1

    need = {t: max(0, TARGET - by_t.get(t, 0)) for t in TOPICS}
    print("after purge topic counts", dict(by_t))
    print("need", need, "sum", sum(need.values()))

    used = {
        str(x.get("external_id") or "").strip()
        for x in cat["items"]
        if x.get("external_id")
    }
    (WORK / "ae_used_bvids.json").write_text(
        json.dumps(sorted(used), ensure_ascii=False) + "\n", encoding="utf-8"
    )

    added: list[dict] = []
    if sum(need.values()) > 0:
        script = write_search_script({t: n for t, n in need.items() if n > 0})
        subprocess.check_call(
            ["scp", "-o", "BatchMode=yes", str(WORK / "ae_used_bvids.json"), f"{HOST}:/tmp/ae_used_bvids.json"]
        )
        subprocess.check_call(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                str(WORK / "ecs_audit_replace_cfg.json"),
                f"{HOST}:/tmp/ecs_audit_replace_cfg.json",
            ]
        )
        subprocess.check_call(
            ["scp", "-o", "BatchMode=yes", str(script), f"{HOST}:/tmp/ecs_audit_replace_search.py"]
        )
        proc = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", HOST, f"cd /opt/acquireenglish/services/api && .venv/bin/python /tmp/ecs_audit_replace_search.py"],
            capture_output=True,
            text=True,
            timeout=900,
        )
        print(proc.stdout[-2000:] if proc.stdout else "")
        if proc.returncode != 0:
            print("SEARCH FAIL", (proc.stderr or "")[-800:])
            return 1
        subprocess.check_call(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                f"{HOST}:/tmp/audit_replace_candidates.json",
                str(WORK / "audit_replace_candidates.json"),
            ]
        )
        cands = json.loads((WORK / "audit_replace_candidates.json").read_text(encoding="utf-8"))
        # pick per topic
        picked: list[dict] = []
        seen_b = set(used)
        for topic, n in need.items():
            if n <= 0:
                continue
            got = 0
            for c in cands:
                if c.get("topic") != topic:
                    continue
                bvid = c.get("bvid")
                if not bvid or bvid in seen_b:
                    continue
                if REJECT.search(str(c.get("title") or "")):
                    continue
                seen_b.add(bvid)
                picked.append(c)
                got += 1
                if got >= n:
                    break
            print(f"picked {topic}: {got}/{n}")

        LEVELS = ["A0", "A1", "A2", "B1", "B2", "C1"]
        for p in picked:
            topic = p["topic"]
            level = sorted(LEVELS, key=lambda lv: (by_tl[(topic, lv)], LEVELS.index(lv)))[0]
            # 占位等级：按缺口配平选的，不是实测；入库后由 reclassify_catalog.py 按字幕重测
            by_tl[(topic, level)] += 1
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
                str(p.get("title") or "")[:180],
                "--author",
                str(p.get("author") or "Bilibili"),
                "--notes",
                "audit REPLACE swap; spoken-EN preferred; softsub later",
            ]
            if p.get("duration_sec"):
                cmd += ["--duration", str(int(p["duration_sec"]))]
            if p.get("cover_url"):
                cmd += ["--cover-url", str(p["cover_url"])]
            r = subprocess.run(cmd, capture_output=True, text=True)
            if r.returncode != 0:
                print("ADD FAIL", p["bvid"], (r.stderr or r.stdout)[:300])
                by_tl[(topic, level)] -= 1
                continue
            rid = f"loose-bilibili-{topic}-{p['bvid']}"
            added.append({**p, "level": level, "row_id": rid})
            print("ADD OK", rid)

        # promote confirm
        existing = {x.get("id") for x in cj["items"]}
        for a in added:
            rid = a["row_id"]
            if rid in existing:
                continue
            cj["items"].append(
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
                    "reason": "audit swap spoken-EN replacement",
                    "confirm_note": "auto KEEP after audit REPLACE",
                }
            )

    cj["counts"] = {
        "KEEP": sum(1 for x in cj["items"] if x.get("bucket") == "KEEP"),
        "REVIEW": sum(1 for x in cj["items"] if x.get("bucket") == "REVIEW"),
        "DROP": 0,
        "DROPPED": sum(1 for x in cj["items"] if x.get("bucket") == "DROPPED"),
    }
    # softsub inventory refresh later
    CONFIRM.write_text(json.dumps(cj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    # reload catalog after adds
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    keep_now = {x["id"] for x in cj["items"] if x.get("bucket") == "KEEP"}
    by_t2: Counter = Counter()
    for row in cat["items"]:
        if row.get("id") not in keep_now:
            continue
        topic = primary_topic(row)
        if topic:
            by_t2[topic] += 1

    refresh_final_list(keep_now, cat)

    report = {
        "dropped": sorted(drop_ids),
        "replaced_removed": sorted(replace_ids),
        "added": [{"id": a["row_id"], "topic": a["topic"], "bvid": a["bvid"], "title": a.get("title")} for a in added],
        "before_topic_keep_scored": sc.get("topic_keep"),
        "after_topic_counts": dict(by_t2),
        "keep_total": len(keep_now),
        "gaps": {t: max(0, TARGET - by_t2.get(t, 0)) for t in TOPICS},
    }
    (WORK / "audit_swap_report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    summary = {
        "keep_total": report["keep_total"],
        "after_topic_counts": report["after_topic_counts"],
        "gaps": report["gaps"],
        "added_n": len(added),
        "drop_n": len(drop_ids),
        "replace_n": len(replace_ids),
        "added": report["added"],
    }
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
