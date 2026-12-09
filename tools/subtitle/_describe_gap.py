"""Describe the catalog Bilibili rows that had no shared-cache pack."""
import asyncio
import collections
import json
import os

CATALOG = "/opt/acquireenglish/services/api/data/video_classified_catalog.json"
ENV_FILE = "/opt/acquireenglish/services/api/.env"


def dsn() -> str:
    """DATABASE_URL from the environment, else from the api .env on the ECS box."""
    url = os.environ.get("DATABASE_URL", "").strip()
    if not url and os.path.exists(ENV_FILE):
        with open(ENV_FILE, encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                if line.startswith("DATABASE_URL="):
                    url = line.split("=", 1)[1].strip().strip('"').strip("'")
                    break
    if not url:
        raise SystemExit("DATABASE_URL missing (environment or %s)" % ENV_FILE)
    return url.replace("postgresql+asyncpg://", "postgresql://", 1)


DB = dsn()


async def main():
    import asyncpg
    conn = await asyncpg.connect(DB)
    rows = await conn.fetch(
        "select bvid, source_origin, created_at, length(subtitle_en_srt) en_len,"
        " length(subtitle_zh_srt) zh_len from shared_bilibili_subtitles"
    )
    by_upper = {}
    for r in rows:
        by_upper.setdefault(str(r["bvid"]).upper(), []).append(r)

    cat = json.load(open(CATALOG))
    bili = [it for it in cat["items"] if (it.get("source_type") or "") == "bilibili"]

    seeded_today = []
    preexisting = []
    absent = []
    for it in bili:
        up = str(it["external_id"]).upper()
        recs = by_upper.get(up)
        if not recs:
            absent.append(it)
        elif all(str(r["source_origin"]) == "mixed" for r in recs):
            seeded_today.append(it)
        else:
            preexisting.append(it)
    gap = seeded_today + absent
    print("catalog bili", len(bili), "preexisting", len(preexisting), "seeded", len(seeded_today), "absent", len(absent), "gap", len(gap))

    def top(field, n=12):
        c = collections.Counter()
        for it in gap:
            v = it.get(field)
            if isinstance(v, list):
                for x in v:
                    c[str(x)] += 1
            else:
                c[str(v)] += 1
        return c.most_common(n)

    print("authors:", top("author", 10))
    print("levels:", top("level", 8))
    print("skills:", top("skill_tag", 8))
    print("topics:", top("topic_tags", 8))
    print("channels:", top("derived_channels", 8))
    print("reco50:", sum(1 for it in gap if it.get("in_reco50_catalog")))

    durations = [it.get("duration_sec") or 0 for it in gap]
    buckets = collections.Counter()
    for d in durations:
        if d < 120:
            buckets["<2min"] += 1
        elif d < 600:
            buckets["2-10min"] += 1
        elif d < 1200:
            buckets["10-20min"] += 1
        else:
            buckets[">=20min"] += 1
    print("durations:", buckets.most_common(), "avg_sec", int(sum(durations) / max(1, len(durations))))

    for it in gap[:20]:
        print(" -", it["external_id"], "|", (it.get("title") or "")[:52], "|", it.get("author"), "|", it.get("duration_sec"))
    await conn.close()

asyncio.run(main())
