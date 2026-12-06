import asyncio, json, os, re
from pathlib import Path

import httpx
from dotenv import load_dotenv

from app.config import settings

ROOT = Path(settings.media_cache_dir) / "reading" / "tapbooks"
LABELS = ["自然与天气", "植物与生长", "人体与健康", "动物与生命", "交通与日常科学", "环境与生态"]
load_dotenv(Path("/opt/acquireenglish/services/api/.env"))

books = []
for path in sorted(ROOT.glob("tap-science-day-*/book.json")):
    detail = json.loads(path.read_text(encoding="utf-8"))
    books.append((path, detail))

lines = "\n".join(
    f"{str(d['book_id'])[-3:]} | {str(d['title']).split('·', 1)[-1].strip()}" for _, d in books
)
prompt = (
    "把下面 100 篇儿童英语科普短文按内容归入六类之一：\n"
    + "、".join(LABELS)
    + "\n只输出 JSON 对象，键是三位天数，值是类别名，不要解释。\n\n"
    + lines
)


async def main() -> None:
    key = os.getenv("DEEPSEEK_API_KEY", "").strip()
    if not key:
        raise SystemExit("no key")
    async with httpx.AsyncClient(timeout=120) as client:
        resp = await client.post(
            "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": "qwen-max",
                "messages": [{"role": "user", "content": prompt}],
                "temperature": 0,
            },
        )
    text = resp.json()["choices"][0]["message"]["content"]
    match = re.search(r"\{.*\}", text, re.S)
    mapping = json.loads(match.group(0)) if match else {}
    print("mapped", len(mapping))

    catalog_path = ROOT / "catalog.json"
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    for path, detail in books:
        day = str(detail["book_id"])[-3:]
        label = mapping.get(day)
        if label not in LABELS:
            continue
        series = f"100天科普 · {label}"
        detail["category"] = series
        path.write_text(json.dumps(detail, ensure_ascii=False, indent=2), encoding="utf-8")
    for row in catalog.get("books", []):
        if str(row.get("book_id", "")).startswith("tap-science-day-"):
            day = str(row["book_id"])[-3:]
            label = mapping.get(day)
            if label in LABELS:
                row["series"] = f"100天科普 · {label}"
                row["category"] = f"100天科普 · {label}"
    catalog["count"] = len(catalog.get("books", []))
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2), encoding="utf-8")
    counts = {}
    for row in catalog["books"]:
        if str(row.get("book_id", "")).startswith("tap-science-day-"):
            counts[row["series"]] = counts.get(row["series"], 0) + 1
    print(json.dumps(counts, ensure_ascii=False))


asyncio.run(main())
