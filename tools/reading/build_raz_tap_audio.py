"""Build RAZ tapbooks for App 点读 (local-first).

- ``pdf_embedded``: extract page annotation MP3s; missing clips → Edge TTS.
- ``tts`` / image-only pages: PyMuPDF text or Tesseract OCR → Edge TTS.

Writes assets under ``media/reading/tapbooks/{book_id}/`` so nginx ``/media/``
can serve them even when Aliyun OSS is disabled. Optional ``--upload-oss``
mirrors to OSS when the account is healthy.

PDF source order: OSS object → OpenList (Baidu mount).

  cd /opt/acquireenglish/services/api
  PYTHONPATH=/opt/acquireenglish/tools/reading:. \\
    .venv/bin/python /opt/acquireenglish/tools/reading/build_raz_tap_audio.py \\
    --manifest /opt/acquireenglish/tmp/raz_manifest.csv --once
"""
from __future__ import annotations

import argparse
import asyncio
import csv
import hashlib
import json
import os
import shutil
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

os.environ["OSS_INTERNAL_ENDPOINT"] = ""

import httpx
import pymupdf

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
from raz_audio import embedded_audio  # noqa: E402

API = Path("/opt/acquireenglish/services/api")
sys.path.insert(0, str(API))
from dotenv import load_dotenv

load_dotenv(API / ".env")
from app.services import oss_storage  # noqa: E402

TAPBOOKS = API / "media/reading/tapbooks"
WORK_ROOT = API / "media/tmp/raz-tap-build"
OPENLIST_ROOT = "/ae-u44-baidu/分级阅读/RAZ_PDF点读版"
LEVEL_CEFR = {
    level: ("A1" if level in ["AA", *"ABCDE"] else "A2" if level in "FGHIJKLM" else "B1")
    for level in ["AA", *"ABCDEFGHIJKLMNOPQRSTUVWXYZ"]
}
EDGE_VOICE = "en-GB-SoniaNeural"


def log(message: str) -> None:
    print(message, flush=True)


def _env(name: str, default: str = "") -> str:
    return (os.environ.get(name) or default).strip()


def load_dotenv_map() -> dict[str, str]:
    vals: dict[str, str] = {}
    path = API / ".env"
    if not path.is_file():
        return vals
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        vals[k.strip()] = v.strip().strip('"').strip("'")
    return vals


async def edge_synth(text: str, path: Path) -> list[dict]:
    import edge_tts

    com = edge_tts.Communicate(text, EDGE_VOICE, boundary="WordBoundary")
    words: list[dict] = []
    with path.open("wb") as fh:
        async for chunk in com.stream():
            if chunk["type"] == "audio":
                fh.write(chunk["data"])
            elif chunk["type"] == "WordBoundary":
                words.append(
                    {
                        "text": chunk["text"],
                        "start": round(chunk["offset"] / 10_000_000, 3),
                        "duration": round(chunk["duration"] / 10_000_000, 3),
                    }
                )
    if not words or path.stat().st_size == 0:
        raise ValueError("TTS produced no measured word boundaries")
    return words


async def openlist_download(source_rel: str, dest: Path) -> None:
    vals = load_dotenv_map()
    base = (vals.get("OPENLIST_BASE_URL") or "").rstrip("/")
    user = vals.get("OPENLIST_ADMIN_USER") or "admin"
    password = vals.get("OPENLIST_ADMIN_PASSWORD") or ""
    if not base or not password:
        raise RuntimeError("OpenList not configured")
    path = f"{OPENLIST_ROOT}/{source_rel}"
    timeout = httpx.Timeout(connect=30.0, read=900.0, write=120.0, pool=120.0)
    async with httpx.AsyncClient(follow_redirects=True, timeout=timeout) as client:
        login = await client.post(
            f"{base}/api/auth/login",
            json={"username": user, "password": password},
        )
        token = str(((login.json() or {}).get("data") or {}).get("token") or "")
        if not token:
            raise RuntimeError("OpenList login failed")
        meta = await client.post(
            f"{base}/api/fs/get",
            headers={"Authorization": token},
            json={"path": path, "password": ""},
        )
        data = (meta.json() or {}).get("data") or {}
        url = str(data.get("raw_url") or "").strip()
        if not url:
            from urllib.parse import quote

            pub = (vals.get("OPENLIST_PUBLIC_BASE") or base).rstrip("/")
            url = f"{pub}/p{quote(path)}"
        async with client.stream("GET", url, headers={"User-Agent": "pan.baidu.com"}) as resp:
            if resp.status_code >= 400:
                raise RuntimeError(f"OpenList download HTTP {resp.status_code}")
            chunks: list[bytes] = []
            total = 0
            async for chunk in resp.aiter_bytes():
                total += len(chunk)
                if total > 80 * 1024 * 1024:
                    raise RuntimeError("PDF too large")
                chunks.append(chunk)
        dest.write_bytes(b"".join(chunks))


def fetch_pdf(row: dict[str, str], dest: Path, *, allow_openlist: bool) -> str:
    """Return source label: oss | openlist."""
    relative = f"reading/raz-pdf/{row['book_id']}.pdf"
    if oss_storage.oss_configured():
        try:
            if oss_storage.object_exists(relative):
                dest.write_bytes(oss_storage.get_bytes(relative))
                return "oss"
        except Exception as exc:  # noqa: BLE001
            log(f"oss-miss {row['book_id']} {type(exc).__name__}")
    if not allow_openlist:
        raise FileNotFoundError("PDF not on OSS and OpenList disabled")
    asyncio.run(openlist_download(row["source_rel"], dest))
    return "openlist"


def try_oss_put_file(relative: str, path: Path, content_type: str) -> bool:
    try:
        oss_storage.put_file(relative, path, content_type=content_type)
        return True
    except Exception as exc:  # noqa: BLE001
        log(f"oss-put-skip {relative} {type(exc).__name__}")
        return False


def try_oss_put_bytes(relative: str, data: bytes, content_type: str) -> bool:
    try:
        oss_storage.put_bytes(relative, data, content_type=content_type)
        return True
    except Exception as exc:  # noqa: BLE001
        log(f"oss-put-skip {relative} {type(exc).__name__}")
        return False


def build_one(
    row: dict[str, str],
    *,
    upload_oss: bool,
    allow_openlist: bool,
    force: bool = False,
) -> str:
    book_id = row["book_id"]
    folder = TAPBOOKS / book_id
    if (folder / "book.json").is_file() and not force:
        return "skip-tapbook"
    if force and folder.exists():
        shutil.rmtree(folder, ignore_errors=True)

    WORK_ROOT.mkdir(parents=True, exist_ok=True)
    pdf_path = WORK_ROOT / f"{book_id}.pdf"
    work = WORK_ROOT / f"work-{book_id}"
    if work.exists():
        shutil.rmtree(work)
    work.mkdir()

    try:
        src = fetch_pdf(row, pdf_path, allow_openlist=allow_openlist)
    except Exception as exc:  # noqa: BLE001
        shutil.rmtree(work, ignore_errors=True)
        return f"wait-pdf:{type(exc).__name__}"

    digest = hashlib.sha256(pdf_path.read_bytes()).hexdigest()
    revision = "v3-annot-" + digest[:12]
    prefer_tts = (row.get("audio_source") or "").strip() == "tts"

    doc = pymupdf.open(pdf_path)
    pages: list[dict] = []
    bound = 0
    tts_pages = 0
    for index, page in enumerate(doc, start=1):
        pix = page.get_pixmap(matrix=pymupdf.Matrix(150 / 72, 150 / 72), alpha=False, annots=False)
        image_name = f"page-{index:03d}.jpg"
        (work / image_name).write_bytes(pix.tobytes("jpeg"))
        text = " ".join(page.get_text("text").split())
        audio_name = ""
        audio_source = ""
        word_timings: list[dict] = []
        fallback = ""
        alignment: dict = {}

        clips = [] if prefer_tts else embedded_audio(doc, page)
        if clips:
            audio_name = f"page-{index:03d}.mp3"
            (work / audio_name).write_bytes(clips[0]["data"])
            bound += 1
            audio_source = "pdf_embedded"
            alignment = {"method": "annotation_page"}
        else:
            if not text:
                try:
                    import io

                    import pytesseract
                    from PIL import Image

                    img = Image.open(io.BytesIO((work / image_name).read_bytes()))
                    text = " ".join(pytesseract.image_to_string(img, lang="eng").split())
                    if text:
                        fallback = "ocr_tesseract"
                except Exception as ocr_exc:  # noqa: BLE001
                    log(f"ocr-fail {book_id} p{index} {type(ocr_exc).__name__}")
            if text:
                audio_name = f"page-{index:03d}.mp3"
                word_timings = asyncio.run(edge_synth(text, work / audio_name))
                tts_pages += 1
                audio_source = "tts"
                if not fallback:
                    fallback = "no_embedded_clip" if not prefer_tts else "manifest_tts"
                alignment = {"method": "edge_word_boundary"}

        pages.append(
            {
                "index": index,
                "image": f"{revision}/{image_name}",
                "enText": text,
                "zhText": "",
                "words": [],
                "englishAudio": f"{revision}/{audio_name}" if audio_name else "",
                "audioSource": audio_source,
                "audioFallbackReason": fallback,
                "alignment": alignment,
                "wordTimings": word_timings,
            }
        )
    doc.close()

    if bound == 0 and tts_pages == 0:
        pdf_path.unlink(missing_ok=True)
        shutil.rmtree(work, ignore_errors=True)
        return "skip-no-audio"

    cover = work / "cover.jpg"
    shutil.copyfile(work / "page-001.jpg", cover)

    # Always persist on ECS disk for nginx /media/.
    rev_dir = folder / revision
    if rev_dir.exists():
        shutil.rmtree(rev_dir)
    rev_dir.mkdir(parents=True, exist_ok=True)
    for asset in work.iterdir():
        shutil.copy2(asset, rev_dir / asset.name)
        if upload_oss:
            kind = "image/jpeg" if asset.suffix == ".jpg" else "audio/mpeg"
            try_oss_put_file(
                f"reading/tapbooks/{book_id}/{revision}/{asset.name}",
                asset,
                kind,
            )

    sources = {p["audioSource"] for p in pages if p["englishAudio"]}
    audio_source = "mixed" if len(sources) > 1 else next(iter(sources), "none")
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
        "pdf_source": src,
        "preferred_source_filename": row["source_rel"],
        "built_at": datetime.now(timezone.utc).isoformat(),
        "audio_source": audio_source,
        "embedded_audio_pages": bound,
        "tts_audio_pages": tts_pages,
        "has_embedded_audio": bound > 0,
        "cover": f"{revision}/cover.jpg",
        "license_note": "RAZ 内容版权归原出版方，仅用于已获授权的点读学习。",
        "presentation": {"pageMode": "single"},
        "pages": pages,
        "match": "annotation_page" if bound and not tts_pages else "mixed_or_tts",
    }
    data = json.dumps(detail, ensure_ascii=False, indent=2)
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "book.json").write_text(data, encoding="utf-8")
    if upload_oss:
        try_oss_put_bytes(
            f"reading/tapbooks/{book_id}/book.json",
            data.encode(),
            "application/json",
        )
    publish_catalog(detail)
    pdf_path.unlink(missing_ok=True)
    shutil.rmtree(work, ignore_errors=True)
    return f"ok pages={len(pages)} emb={bound} tts={tts_pages} src={src}"


def publish_catalog(detail: dict) -> None:
    import fcntl

    catalog = TAPBOOKS / "catalog.json"
    with (TAPBOOKS / ".catalog-publish.lock").open("a+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        existing = json.loads(catalog.read_text(encoding="utf-8")) if catalog.exists() else {"books": []}
        books = [row for row in existing.get("books", []) if row.get("book_id") != detail["book_id"]]
        books.append(
            {
                "book_id": detail["book_id"],
                "title": detail["title"],
                "level": detail["level"],
                "raz_level": detail["raz_level"],
                "series": "RAZ",
                "built_at": detail["built_at"],
                "pipeline": "tapbook",
                "audio_source": detail["audio_source"],
                "license_note": detail["license_note"],
                "page_count": len(detail["pages"]),
                "cover_relpath": detail["cover"],
                "audio_pipeline_version": 3,
            }
        )
        updated = {"version": int(existing.get("version", 1)) + 1, "count": len(books), "books": books}
        tmp = TAPBOOKS / ".catalog-publish.tmp"
        tmp.write_text(json.dumps(updated, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(catalog)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--book-id", default="")
    parser.add_argument("--sleep", type=float, default=0.2)
    parser.add_argument(
        "--upload-oss",
        action="store_true",
        help="Also mirror assets to OSS (skip when account is disabled)",
    )
    parser.add_argument(
        "--no-openlist",
        action="store_true",
        help="Do not fall back to OpenList when OSS PDF is missing",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Rebuild even when book.json already exists (replaces local assets)",
    )
    args = parser.parse_args()
    os.environ["OSS_INTERNAL_ENDPOINT"] = ""
    if hasattr(oss_storage, "clear_bucket_cache"):
        oss_storage.clear_bucket_cache()

    rows = list(csv.DictReader(args.manifest.open(encoding="utf-8-sig")))
    if args.book_id:
        rows = [r for r in rows if r.get("book_id") == args.book_id]
    built = skipped = failed = waited = 0
    for row in rows:
        book_id = row.get("book_id") or "?"
        if args.limit and built >= args.limit:
            break
        started = time.perf_counter()
        try:
            status = build_one(
                row,
                upload_oss=args.upload_oss,
                allow_openlist=not args.no_openlist,
                force=args.force,
            )
        except Exception as exc:  # noqa: BLE001
            failed += 1
            log(f"FAIL {book_id} {type(exc).__name__}: {exc}"[:300])
            continue
        if status.startswith("ok"):
            built += 1
            log(f"{status} {book_id} {time.perf_counter() - started:.1f}s built={built}")
        elif status.startswith("wait-pdf"):
            waited += 1
            log(f"{status} {book_id}")
        else:
            skipped += 1
            if status != "skip-tapbook":
                log(f"{status} {book_id}")
        time.sleep(args.sleep)
    log(f"finished built={built} skipped={skipped} wait_pdf={waited} failed={failed}")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
