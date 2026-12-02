#!/usr/bin/env python3
"""Fast-path: Book Dash markdown+images → TapBook packages → ECS upload.

Skips PDF/OCR/agent QA. Builds karaoke-ready books from gh-pages text + page
images, Edge TTS page narration + wordTimings, then exports and uploads.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CANDIDATES = Path(__file__).with_name("bookdash_intake") / "candidates.json"
WORK = ROOT / "tools" / "tapbook" / ".work" / "bookdash-batch"
STAGING = ROOT / "services" / "api" / "media" / "reading" / "tapbooks"
VENV_PY = ROOT / "tools" / "tapbook" / ".venv-tapbook" / "bin" / "python"
GEN_AUDIO = ROOT / "tools" / "tapbook" / "scripts" / "generate_audio.py"
EXPORT = ROOT / "tools" / "reading" / "tapbook_package_export.py"
UPLOAD = ROOT / "tools" / "reading" / "tapbook_upload_to_ecs.py"

IMAGE_RE = re.compile(
    r"!\[([^\]]*)\]\((?:\{\{\s*site\.image-set\s*\}\}/|images/)([^)]+)\)",
    re.IGNORECASE,
)
FRONT_MATTER_RE = re.compile(r"^---\s*\n.*?\n---\s*\n", re.DOTALL)


def fetch(url: str, dest: Path | None = None, *, retries: int = 6) -> bytes:
    last: Exception | None = None
    for attempt in range(retries):
        try:
            # curl is more resilient to intermittent GitHub SSL resets.
            cmd = [
                "curl",
                "-fsSL",
                "--retry",
                "3",
                "--retry-delay",
                "1",
                "-A",
                "AcquireEnglish-BookDashBatch/1.0",
                url,
            ]
            result = subprocess.run(cmd, capture_output=True, timeout=90, check=False)
            if result.returncode != 0 or not result.stdout:
                raise RuntimeError(
                    (result.stderr or b"").decode("utf-8", errors="replace")[:300]
                    or f"curl exit {result.returncode}"
                )
            data = result.stdout
            if dest is not None:
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
            return data
        except (RuntimeError, TimeoutError, OSError) as exc:
            last = exc
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"fetch failed {url}: {last}")


def parse_pages(markdown: str) -> list[dict]:
    body = FRONT_MATTER_RE.sub("", markdown).strip()
    pages: list[dict] = []
    parts = IMAGE_RE.split(body)
    # split → [pre, alt, file, text, alt, file, text, ...]
    i = 1
    while i + 1 < len(parts):
        alt = (parts[i] or "").strip()
        image_file = Path(parts[i + 1].strip()).name
        text_chunk = parts[i + 2] if i + 2 < len(parts) else ""
        # Drop markdown headings from caption text.
        lines = []
        for line in text_chunk.splitlines():
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            lines.append(s)
        en = re.sub(r"\s+", " ", " ".join(lines)).strip()
        pages.append(
            {
                "image_file": image_file,
                "alt": alt or Path(image_file).stem,
                "enText": en,
            }
        )
        i += 3
    return pages


def build_book_json(title: str, pages_meta: list[dict], *, license_note: str) -> dict:
    pages = []
    for idx, meta in enumerate(pages_meta, start=1):
        en = meta["enText"]
        # Fast path: skip per-word MP3s. Karaoke uses page EN audio + wordTimings.
        page = {
            "index": idx,
            "kind": "story" if en else "image",
            "image": f"assets/page-{idx:03d}{Path(meta['image_file']).suffix.lower() or '.jpg'}",
            "alt": meta["alt"],
            "enText": en,
            "zhText": "",
            "words": [],
            "sentences": [],
            "reviewStatus": "auto",
            "wordTimings": [],
            "englishAudio": None,
            "chineseAudio": None,
        }
        pages.append(page)
    return {
        "schemaVersion": 1,
        "title": title,
        "sourceLanguage": "en",
        "translationLanguage": "zh",
        "license_note": license_note,
        "series": "book-dash",
        "presentation": {"pageMode": "single"},
        "readerTheme": {
            "preset": "storybook",
            "source": "fallback",
            "confidence": "low",
            "reason": "fast batch intake",
        },
        "voices": {
            "en": "en-US-JennyNeural",
            "zh": "zh-CN-XiaoxiaoNeural",
        },
        "pages": pages,
    }


def run(cmd: list[str]) -> None:
    print("+", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)


def process_book(
    book: dict,
    *,
    skip_upload: bool,
    force: bool,
) -> dict:
    slug = book["slug"]
    title = book["title"]
    text_url = book.get("text_url") or ""
    if not text_url:
        return {"slug": slug, "status": "skipped", "error": "no text_url"}

    book_id = f"tap-{slug}"[:80]
    staged = STAGING / book_id
    if staged.is_dir() and (staged / "book.json").is_file() and not force:
        if not skip_upload:
            run([sys.executable, str(UPLOAD), str(staged)])
        return {"slug": slug, "status": "reused", "book_id": book_id}

    work = WORK / slug
    if work.exists() and force:
        shutil.rmtree(work)
    work.mkdir(parents=True, exist_ok=True)
    assets = work / "assets"
    assets.mkdir(exist_ok=True)

    md = fetch(text_url).decode("utf-8", errors="replace")
    pages_meta = parse_pages(md)
    if not pages_meta:
        return {"slug": slug, "status": "failed", "error": "no pages parsed"}

    built_pages = []
    for idx, meta in enumerate(pages_meta, start=1):
        image_name = meta["image_file"]
        raw_url = (
            "https://raw.githubusercontent.com/bookdash/bookdash-books/"
            f"gh-pages/{slug}/en/images/{image_name}"
        )
        suffix = Path(image_name).suffix.lower() or ".jpg"
        dest_name = f"page-{idx:03d}{suffix}"
        dest = assets / dest_name
        try:
            fetch(raw_url, dest)
        except RuntimeError:
            # cover.jpg fallback for missing numbered art
            cover_url = (
                "https://raw.githubusercontent.com/bookdash/bookdash-books/"
                f"gh-pages/{slug}/en/images/cover.jpg"
            )
            fetch(cover_url, dest)
        meta = dict(meta)
        meta["image_file"] = dest_name
        built_pages.append(meta)

    license_note = f"{book.get('license') or 'CC-BY-4.0'} · Book Dash · {book.get('source_url') or ''}".strip()
    book_json = build_book_json(title, built_pages, license_note=license_note)
    if book.get("category"):
        book_json["category"] = book["category"]
    (work / "book.json").write_text(
        json.dumps(book_json, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    py = str(VENV_PY if VENV_PY.is_file() else sys.executable)
    run(
        [
            py,
            str(GEN_AUDIO),
            "build",
            str(work / "book.json"),
            "--root",
            str(work),
            "--voice-en",
            "en-US-JennyNeural",
            "--voice-zh",
            "zh-CN-XiaoxiaoNeural",
        ]
    )

    run(
        [
            sys.executable,
            str(EXPORT),
            str(work),
            "--output",
            str(STAGING),
            "--book-id",
            book_id,
            "--level",
            "A1",
            "--license-note",
            license_note,
            "--category",
            str(book.get("category") or ""),
            "--series",
            "book-dash",
        ]
    )

    if not skip_upload:
        run([sys.executable, str(UPLOAD), str(STAGING / book_id)])

    return {
        "slug": slug,
        "status": "ok",
        "book_id": book_id,
        "pages": len(built_pages),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limit", type=int, default=0, help="Process only N books")
    parser.add_argument("--slug", action="append", default=[], help="Only these slugs")
    parser.add_argument("--skip-upload", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument(
        "--start-at",
        default="",
        help="Skip candidates until this slug (inclusive)",
    )
    args = parser.parse_args()

    books = json.loads(CANDIDATES.read_text(encoding="utf-8"))
    if args.slug:
        want = set(args.slug)
        books = [b for b in books if b["slug"] in want]
    if args.start_at:
        seen = False
        filtered = []
        for b in books:
            if b["slug"] == args.start_at:
                seen = True
            if seen:
                filtered.append(b)
        books = filtered
    if args.limit > 0:
        books = books[: args.limit]

    WORK.mkdir(parents=True, exist_ok=True)
    STAGING.mkdir(parents=True, exist_ok=True)
    report = []
    for i, book in enumerate(books, start=1):
        print(f"\n=== [{i}/{len(books)}] {book['slug']} ===", flush=True)
        try:
            row = process_book(
                book,
                skip_upload=args.skip_upload,
                force=args.force,
            )
        except Exception as exc:  # keep batch going
            row = {"slug": book["slug"], "status": "failed", "error": str(exc)}
            print("FAILED:", exc, flush=True)
        report.append(row)
        (WORK / "batch-report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

    ok = sum(1 for r in report if r.get("status") in {"ok", "reused"})
    print(f"\nDone: {ok}/{len(report)} succeeded")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0 if ok == len(report) else 1


if __name__ == "__main__":
    raise SystemExit(main())
