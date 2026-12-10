"""Bind each RAZ page to the original audio already embedded on that page.

These 点读 PDFs keep one MP3 on the page annotation. The page image and that
clip are published as a tapbook. Word timings are left empty: the PDF has no
text layer, and the reader already highlights caption words from the clip
length. This does not invent timings and does not replace a native clip with TTS.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import shutil
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

import pymupdf

from raz_audio import embedded_audio

API = Path("/opt/acquireenglish/services/api")
sys.path.insert(0, str(API))
from dotenv import load_dotenv

load_dotenv(API / ".env")
from app.services import oss_storage  # noqa: E402

TAPBOOKS = API / "media/reading/tapbooks"
LEVEL_CEFR = {
    level: ("A1" if level in ["AA", *"ABCDE"] else "A2" if level in "FGHIJKLM" else "B1")
    for level in ["AA", *"ABCDEFGHIJKLMNOPQRSTUVWXYZ"]
}


def log(message: str) -> None:
    print(message, flush=True)


def uploader_alive() -> bool:
    proc = Path("/proc")
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            command = (entry / "cmdline").read_bytes().replace(b"\x00", b" ").decode("utf-8", "replace")
        except OSError:
            continue
        if "import_raz_pdfs_to_oss.py" in command:
            return True
    return False


def build_one(row: dict[str, str]) -> str:
    book_id = row["book_id"]
    folder = TAPBOOKS / book_id
    if (folder / "book.json").is_file():
        return "skip-tapbook"
    relative_pdf = f"reading/raz-pdf/{book_id}.pdf"
    if not oss_storage.object_exists(relative_pdf):
        return "wait-pdf"
    pdf_path = Path("/tmp/raz-tap-src.pdf")
    pdf_path.write_bytes(oss_storage.get_bytes(relative_pdf))
    digest = hashlib.sha256(pdf_path.read_bytes()).hexdigest()
    revision = "v3-annot-" + digest[:12]
    work = Path("/tmp/raz-tap-work")
    if work.exists():
        shutil.rmtree(work)
    work.mkdir()
    doc = pymupdf.open(pdf_path)
    pages = []
    bound = 0
    for index, page in enumerate(doc, start=1):
        pix = page.get_pixmap(matrix=pymupdf.Matrix(150 / 72, 150 / 72), alpha=False, annots=False)
        image_name = f"page-{index:03d}.jpg"
        image_bytes = pix.tobytes("jpeg")
        (work / image_name).write_bytes(image_bytes)
        clips = embedded_audio(doc, page)
        audio_name = ""
        if clips:
            audio_name = f"page-{index:03d}.mp3"
            (work / audio_name).write_bytes(clips[0]["data"])
            bound += 1
        text = " ".join(page.get_text("text").split())
        pages.append({
            "index": index,
            "image": f"{revision}/{image_name}",
            "enText": text,
            "zhText": "",
            "words": [],
            "englishAudio": f"{revision}/{audio_name}" if audio_name else "",
            "audioSource": "pdf_embedded" if audio_name else "",
            "audioFallbackReason": "",
            "alignment": {"method": "annotation_page"} if audio_name else {},
            "wordTimings": [],
        })
    doc.close()
    if bound == 0:
        pdf_path.unlink(missing_ok=True)
        shutil.rmtree(work, ignore_errors=True)
        return "skip-no-audio"
    cover = work / "cover.jpg"
    shutil.copyfile(work / "page-001.jpg", cover)
    prefix = f"reading/tapbooks/{book_id}/{revision}"
    for asset in work.iterdir():
        kind = "image/jpeg" if asset.suffix == ".jpg" else "audio/mpeg"
        oss_storage.put_file(f"{prefix}/{asset.name}", asset, content_type=kind)
    detail = {
        "schemaVersion": 1,
        "book_id": book_id,
        "title": row["title"],
        "level": LEVEL_CEFR.get(row["level"], "A1"),
        "raz_level": row["level"],
        "series": "RAZ",
        "sourceLanguage": "en",
        "translationLanguage": "zh-CN",
        "pipeline": "tapbook",
        "audio_pipeline_version": 3,
        "source_sha256": digest,
        "preferred_source_filename": row["source_rel"],
        "built_at": datetime.now(timezone.utc).isoformat(),
        "audio_source": "pdf_embedded",
        "embedded_audio_pages": bound,
        "has_embedded_audio": True,
        "cover": f"{revision}/cover.jpg",
        "license_note": "RAZ 内容版权归原出版方，仅用于已获授权的点读学习。",
        "presentation": {"pageMode": "single"},
        "pages": pages,
        "match": "annotation_page",
    }
    data = json.dumps(detail, ensure_ascii=False, indent=2)
    oss_storage.put_bytes(f"reading/tapbooks/{book_id}/book.json", data.encode(), content_type="application/json")
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "book.json").write_text(data, encoding="utf-8")
    publish_catalog(detail)
    pdf_path.unlink(missing_ok=True)
    shutil.rmtree(work, ignore_errors=True)
    return f"ok {len(pages)} {bound}"


def publish_catalog(detail: dict) -> None:
    import fcntl

    catalog = TAPBOOKS / "catalog.json"
    with (TAPBOOKS / ".catalog-publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        existing = json.loads(catalog.read_text(encoding="utf-8")) if catalog.exists() else {"books": []}
        books = [row for row in existing.get("books", []) if row.get("book_id") != detail["book_id"]]
        books.append({
            "book_id": detail["book_id"],
            "title": detail["title"],
            "level": detail["level"],
            "raz_level": detail["raz_level"],
            "series": "RAZ",
            "built_at": detail["built_at"],
            "pipeline": "tapbook",
            "audio_source": "pdf_embedded",
            "license_note": detail["license_note"],
            "page_count": len(detail["pages"]),
            "cover_relpath": detail["cover"],
            "audio_pipeline_version": 3,
        })
        updated = {"version": int(existing.get("version", 1)) + 1, "count": len(books), "books": books}
        tmp = TAPBOOKS / ".catalog-publish.tmp"
        tmp.write_text(json.dumps(updated, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(catalog)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()
    rows = list(csv.DictReader(args.manifest.open(encoding="utf-8-sig")))
    built = 0
    while True:
        progressed = 0
        for row in rows:
            if row.get("audio_source") != "pdf_embedded":
                continue
            if args.limit and built >= args.limit:
                break
            started = time.perf_counter()
            try:
                status = build_one(row)
            except Exception as exc:
                log(f"FAIL {row.get('book_id', '?')} {type(exc).__name__}: {exc}")
                continue
            if status.startswith("ok"):
                built += 1
                progressed += 1
                log(f"{status} {row['book_id']} {time.perf_counter() - started:.1f}s")
            elif status != "wait-pdf":
                log(f"{status} {row['book_id']}")
        if args.once or args.limit or (progressed == 0 and not uploader_alive()):
            log(f"finished built={built}")
            return
        time.sleep(20)


if __name__ == "__main__":
    main()
