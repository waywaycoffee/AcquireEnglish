"""Find the user's 情景英语 course rows and check per-page subtitle coverage."""
import asyncio
import collections
import os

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
        "select id, user_id, title, source, external_id, watch_url,"
        " coalesce(length(subtitle_en_srt),0) en, coalesce(length(subtitle_zh_srt),0) zh, created_at"
        " from user_link_courses where title like '%高频%' or title like '%情景%'"
        " or title like '%Baggage%' or title like '%行李%' order by id"
    )
    print("matching link courses:", len(rows))
    groups = collections.Counter()
    for r in rows:
        groups[(r["external_id"], (r["title"] or "")[:34])] += 1
        print(" ", r["id"], r["user_id"], r["external_id"], "en", r["en"], "zh", r["zh"], "|", (r["title"] or "")[:40])
    print("--- groups ---")
    for k, v in groups.most_common(15):
        print(" ", k, v)
    await conn.close()

asyncio.run(main())
