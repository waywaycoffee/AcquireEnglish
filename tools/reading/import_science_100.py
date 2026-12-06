"""Import the 100-day science reader PDF into the TapBook shelf.

Each day is one book with two source pages: Science Reader + Practice Page.
English narration is generated with Edge TTS (word timings approximated from
sentence boundaries); the practice page stays silent.

Run from services/api with PYTHONPATH=. so `app` resolves.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path

import edge_tts
import httpx
import pymupdf
from PIL import Image
from dotenv import load_dotenv

from app.config import settings
from app.services import oss_storage
from app.services.exam_ocr import ocr_page_image

DAYS_START_PAGE = 3  # first three pages are cover / contents / how-to
PAGES_PER_DAY = 2
DAY_RE = re.compile(r"^Day\s*(\d{3})", re.MULTILINE)

THEMES = [
    ("100天科普 · 自然与天气", ("rain", "moon", "volcano", "shadow", "wind", "snow", "cloud", "sun", "sky", "rainbow", "storm", "ocean", "river", "ice", "season", "light")),
    ("100天科普 · 植物与生长", ("plant", "seed", "root", "leaf", "flower", "tree", "apple", "pumpkin", "cactus", "grow", "garden", "fruit")),
    ("100天科普 · 人体与健康", ("ear", "heart", "sleep", "brain", "body", "tooth", "bone", "muscle", "blood", "eye", "skin", "food", "health", "exercise")),
    ("100天科普 · 动物与生命", ("bee", "animal", "bird", "fish", "insect", "whale", "ant", "butterfly", "frog", "penguin", "turtle", "worm", "camel", "polar bear", "nest", "egg")),
    ("100天科普 · 交通与日常科学", ("boat", "bicycle", "wheel", "brake", "car", "train", "plane", "rocket", "machine", "electric", "magnet", "phone", "engine")),
    ("100天科普 · 环境与生态", ("soil", "earth", "environment", "recycle", "pollution", "forest", "desert", "water cycle", "climate")),
]
FALLBACK_THEME = "100天科普 · 综合"


def theme_for(title: str, category: str) -> str:
    text = f"{title} {category}".lower()
    for label, keys in THEMES:
        if any(key in text for key in keys):
            return label
    return FALLBACK_THEME


def clean_ocr(text: str) -> list[str]:
    return [line.strip() for line in text.splitlines() if line.strip()]


def parse_reader(text: str, day: int) -> tuple[str, str]:
    lines = clean_ocr(text)
    marker = next((i for i, line in enumerate(lines) if DAY_RE.match(line)), None)
    if marker is not None and marker <= 2:
        # Header-first layout: Day NNN / Science Reader / CATEGORY / Title / body
        body = [line for line in lines[marker + 1:] if not line.lower().startswith("science reader")]
        if len(body) >= 2:
            title = body[1]
            narrative_lines = body[2:]
        else:
            title, narrative_lines = f"Day {day:03d}", body
    else:
        body = lines[: marker if marker is not None else len(lines)]
        if len(body) >= 2:
            title = body[1]
            narrative_lines = body[2:]
        else:
            title, narrative_lines = f"Day {day:03d}", body
    # Some pages omit the "Day NNN" block; stop at the numbered step list.
    cut = next((i for i, line in enumerate(narrative_lines) if re.match(r"^(\d+)\s+", line)), None)
    if cut is not None:
        narrative_lines = narrative_lines[:cut]
    return title, " ".join(narrative_lines).strip()


async def ocr_page_with_retry(page: pymupdf.Page) -> str:
    best = ""
    for dpi in (150, 200):
        text = await ocr_page_image(page.get_pixmap(dpi=dpi, alpha=False).tobytes("png"))
        if len(text) > len(best):
            best = text
        if len(best) >= 80:
            break
    return best


async def translate(text: str) -> str:
    key = os.getenv("DEEPSEEK_API_KEY", "").strip()
    if not key or not text:
        return ""
    base = os.getenv("DEEPSEEK_BASE_URL", "https://dashscope.aliyuncs.com/compatible-mode/v1").rstrip("/")
    async with httpx.AsyncClient(timeout=60.0) as client:
        resp = await client.post(
            f"{base}/chat/completions",
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": "qwen-max",
                "messages": [
                    {"role": "system", "content": "把英文翻译成简洁、自然的中文，只输出译文。"},
                    {"role": "user", "content": text},
                ],
                "temperature": 0.2,
            },
        )
    if resp.status_code >= 400:
        return ""
    return str(resp.json()["choices"][0]["message"]["content"]).strip()


async def synth(text: str, mp3: Path) -> list[dict]:
    com = edge_tts.Communicate(text, "en-US-AriaNeural")
    timings: list[dict] = []
    with open(mp3, "wb") as handle:
        async for chunk in com.stream():
            if chunk["type"] == "audio":
                handle.write(chunk["data"])
            elif chunk["type"] == "SentenceBoundary":
                words = [word for word in str(chunk["text"]).split() if word]
                if not words:
                    continue
                total = chunk["duration"] / 10_000_000
                weights = [max(2, len(re.sub(r"[^A-Za-z0-9']", "", word))) for word in words]
                total_weight = sum(weights)
                start = chunk["offset"] / 10_000_000
                for word, weight in zip(words, weights):
                    duration = total * weight / total_weight
                    timings.append(
                        {"text": word, "start": round(start, 3), "duration": round(duration, 3)}
                    )
                    start += duration
    return timings


async def build_day(doc: pymupdf.Document, day: int) -> dict:
    reader_no = DAYS_START_PAGE + (day - 1) * PAGES_PER_DAY
    practice_no = reader_no + 1
    reader_text = await ocr_page_with_retry(doc[reader_no])
    title_en, narrative = parse_reader(reader_text, day)
    if len(narrative) < 60:
        raise RuntimeError(f"Day {day:03d} 正文过短：{reader_text[:120]!r}")

    book_id = f"tap-science-day-{day:03d}"
    root = Path(settings.media_cache_dir) / "reading" / "tapbooks" / book_id
    (root / "assets").mkdir(parents=True, exist_ok=True)
    (root / "audio").mkdir(parents=True, exist_ok=True)

    for index, page_no in enumerate([reader_no, practice_no]):
        kind = "reader" if index == 0 else "practice"
        pix = doc[page_no].get_pixmap(dpi=150, alpha=False)
        pix.save(str(root / "assets" / f"day-{day:03d}-{kind}.jpg"), jpg_quality=86)

    cover = Image.open(root / "assets" / f"day-{day:03d}-reader.jpg")
    cover.thumbnail((720, 720))
    cover.save(root / "cover.jpg", quality=85)

    mp3 = root / "audio" / f"day-{day:03d}-en.mp3"
    timings = await synth(narrative, mp3)
    zh_text = await translate(narrative)

    detail = {
        "schemaVersion": 1,
        "book_id": book_id,
        "title": f"Day {day:03d} · {title_en}",
        "level": "A1",
        "sourceLanguage": "en",
        "translationLanguage": "zh-CN",
        "pipeline": "tapbook",
        "built_at": datetime.now(timezone.utc).isoformat(),
        "license_note": "内容版权归原出版方所有，仅用于已获授权的点读学习。",
        "presentation": {"pageMode": "single"},
        "readerTheme": {"preset": "storybook", "source": "auto", "confidence": "low"},
        "pages": [
            {
                "index": 0,
                "image": f"assets/day-{day:03d}-reader.jpg",
                "englishAudio": f"audio/day-{day:03d}-en.mp3",
                "chineseAudio": "",
                "enText": narrative,
                "zhText": zh_text,
                "words": [],
                "wordTimings": timings,
            },
            {
                "index": 1,
                "image": f"assets/day-{day:03d}-practice.jpg",
                "englishAudio": "",
                "chineseAudio": "",
                "enText": "",
                "zhText": "",
                "words": [],
                "wordTimings": [],
            },
        ],
    }
    for path in root.rglob("*"):
        if path.is_file():
            rel = str(path.relative_to(root)).replace("\\", "/")
            oss_storage.put_file(f"reading/tapbooks/{book_id}/{rel}", path)

    detail["category"] = theme_for(title_en, clean_ocr(reader_text)[0] if clean_ocr(reader_text) else "")
    (root / "book.json").write_text(json.dumps(detail, ensure_ascii=False, indent=2), encoding="utf-8")

    return {
        "book_id": book_id,
        "title": detail["title"],
        "series": detail["category"],
        "chars": len(narrative),
        "timings": len(timings),
        "zh": bool(zh_text),
    }


async def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pdf", required=True)
    parser.add_argument("--start", type=int, default=1)
    parser.add_argument("--end", type=int, default=3)
    args = parser.parse_args()

    load_dotenv(Path(os.getcwd()) / ".env")
    doc = pymupdf.open(args.pdf)
    results = []
    failures = []
    for day in range(args.start, args.end + 1):
        try:
            result = await build_day(doc, day)
            results.append(result)
            print(json.dumps(result, ensure_ascii=False), flush=True)
        except Exception as exc:  # keep batch moving; report at the end
            failures.append({"day": day, "error": str(exc)})
            print(json.dumps({"day": day, "error": str(exc)}, ensure_ascii=False), flush=True)
    doc.close()
    rebuild_catalog()
    print(f"done {len(results)} books, failures {len(failures)}", flush=True)
    for row in failures:
        print("FAIL", json.dumps(row, ensure_ascii=False), flush=True)



def rebuild_catalog() -> None:
    """Merge 100-day books into the shared catalog without dropping other series."""
    root = Path(settings.media_cache_dir) / "reading" / "tapbooks"
    catalog_path = root / "catalog.json"
    existing: dict = {"version": 1, "books": []}
    if catalog_path.is_file():
        try:
            existing = json.loads(catalog_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            existing = {"version": 1, "books": []}
    books = [b for b in existing.get("books", []) if isinstance(b, dict)
             and not str(b.get("book_id", "")).startswith("tap-science-day-")]
    for path in sorted(root.glob("tap-science-day-*/book.json")):
        detail = json.loads(path.read_text(encoding="utf-8"))
        book_id = str(detail.get("book_id") or path.parent.name)
        books.append({
            "book_id": book_id,
            "title": detail.get("title") or book_id,
            "level": detail.get("level") or "A1",
            "page_count": len(detail.get("pages") or []),
            "cover_relpath": "cover.jpg",
            "built_at": detail.get("built_at"),
            "pipeline": "tapbook",
            "series": detail.get("category") or FALLBACK_THEME,
            "category": detail.get("category") or FALLBACK_THEME,
            "license_note": detail.get("license_note"),
        })
    data = {"version": int(existing.get("version") or 1), "count": len(books), "books": books}
    catalog_path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"catalog {len(books)} books", flush=True)


if __name__ == "__main__":
    asyncio.run(main())
