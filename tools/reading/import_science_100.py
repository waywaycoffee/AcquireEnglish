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


def clean_ocr(text: str) -> list[str]:
    return [line.strip() for line in text.splitlines() if line.strip()]


def parse_reader(text: str, day: int) -> tuple[str, str]:
    lines = clean_ocr(text)
    marker = next((i for i, line in enumerate(lines) if DAY_RE.match(line)), None)
    body = lines[: marker if marker is not None else len(lines)]
    if len(body) < 2:
        return f"Day {day:03d}", " ".join(body)
    title = body[1]
    narrative = " ".join(body[2:]).strip()
    return title, narrative


async def translate(text: str) -> str:
    key = os.getenv("DEEPSEEK_API_KEY", "").strip()
    if not key or not text:
        return ""
    base = os.getenv("DEEPSEEK_BASE_URL", "https://api.deepseek.com").rstrip("/")
    async with httpx.AsyncClient(timeout=60.0) as client:
        resp = await client.post(
            f"{base}/chat/completions",
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": "deepseek-chat",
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
    reader_text = await ocr_page_image(
        doc[reader_no].get_pixmap(dpi=150, alpha=False).tobytes("png")
    )
    title_en, narrative = parse_reader(reader_text, day)
    if not narrative:
        raise RuntimeError(f"Day {day:03d} 未提取到正文")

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
    (root / "book.json").write_text(json.dumps(detail, ensure_ascii=False, indent=2), encoding="utf-8")

    for path in root.rglob("*"):
        if path.is_file():
            rel = str(path.relative_to(root)).replace("\\", "/")
            oss_storage.put_file(f"reading/tapbooks/{book_id}/{rel}", path)

    return {
        "book_id": book_id,
        "title": detail["title"],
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
    for day in range(args.start, args.end + 1):
        result = await build_day(doc, day)
        results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
    doc.close()
    print(f"done {len(results)} books")


if __name__ == "__main__":
    asyncio.run(main())
