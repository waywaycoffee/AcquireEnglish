"""Resumable private Cambridge library ingestion. Run on the API host.

Input: OpenList snapshot [files, errors]. No executable extraction or URL logging.
Only a private content-addressed archive is written. This never promotes OCR to
an answer key or adds unverified papers to the student-facing mock exam index.
"""
import argparse
import asyncio
import gzip
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import sqlite3
import subprocess
import tempfile
import time
import zipfile
from xml.etree import ElementTree

MEDIA = {".mp3", ".mp4", ".wav", ".m4a"}
OFFICE = {".pptx", ".docx", ".xlsx", ".epub"}
SKIP = {"", ".exe", ".dmg", ".bin", ".ds_store"}
PREFIX = "exam/cambridge/library/v1/"
SCHEMA = """
CREATE TABLE IF NOT EXISTS sources(
 path TEXT PRIMARY KEY, level TEXT NOT NULL, size INTEGER, ext TEXT,
 status TEXT NOT NULL, attempts INTEGER DEFAULT 0, error TEXT, sha TEXT);
CREATE TABLE IF NOT EXISTS assets(
 sha TEXT PRIMARY KEY, object_key TEXT, metadata_key TEXT, kind TEXT,
 units INTEGER, duration REAL, needs_review INTEGER);
CREATE TABLE IF NOT EXISTS sections(
 sha TEXT, ordinal INTEGER, unit INTEGER, title TEXT, PRIMARY KEY(sha,ordinal));
"""


def initialize(db, rows):
    db.executescript(SCHEMA)
    for path, size in rows:
        level = path[:3].lower()
        parts = PurePosixPath(path)
        if level not in {"ket", "pet", "fce"} or ".." in parts.parts or "\\" in path:
            raise ValueError("unexpected source path")
        ext = parts.suffix.lower()
        state = "excluded" if ext in SKIP or size <= 0 else "queued"
        db.execute("""INSERT INTO sources(path,level,size,ext,status) VALUES(?,?,?,?,?)
                   ON CONFLICT(path) DO UPDATE SET status=excluded.status, size=excluded.size,
                   attempts=0, error=NULL, sha=NULL WHERE sources.size!=excluded.size""",
                   (path, level, size, ext, state))
    db.commit()


def pdf_pages(file):
    import pymupdf
    pages, headings = [], []
    with pymupdf.open(file) as doc:
        if doc.needs_pass:
            raise ValueError("encrypted")
        for page in doc:
            text = page.get_text(sort=True).strip()
            ocr = len(re.sub(r"\W", "", text)) < 35
            if ocr:
                ratio = min(2.0, 1350 / max(page.rect.width, page.rect.height))
                image = page.get_pixmap(matrix=pymupdf.Matrix(ratio, ratio),
                                        colorspace=pymupdf.csGRAY)
                png = image.tobytes("png")
                del image
                # Scans rarely reuse images. Drop decoded pages before Tesseract
                # runs so the import worker stays below its RSS watchdog limit.
                pymupdf.TOOLS.store_shrink(0)
                proc = subprocess.run(["tesseract", "stdin", "stdout", "-l", "eng"],
                                      input=png, capture_output=True,
                                      timeout=70, check=True)
                del png
                text = proc.stdout.decode("utf8", "replace").strip()
            n = page.number + 1
            pages.append({"page": n, "ocr": ocr, "text": text})
            for m in re.finditer(r"(?im)^\s*((?:practice\s+)?test|part|unit|paper)\s*([1-9]\d?)\b", text[:600]):
                headings.append([n, m.group(1).lower() + " " + m.group(2)])
    if not pages:
        raise ValueError("empty PDF")
    return dict(kind="pdf", units=len(pages), pages=pages, sections=headings, needs_review=True)


def inspect_file(file, ext):
    if ext == ".pdf":
        return pdf_pages(file)
    if ext in MEDIA:
        data = subprocess.run(["ffprobe", "-protocol_whitelist", "file", "-v", "error",
                               "-show_entries", "format=duration:stream=codec_name,codec_type,width,height",
                               "-of", "json", str(file)], capture_output=True, timeout=90, check=True)
        meta = json.loads(data.stdout)
        duration = float(meta["format"]["duration"])
        if not duration > 0 or not meta["streams"]:
            raise ValueError("empty media")
        return dict(kind="video" if any(x["codec_type"] == "video" and
                    x.get("codec_name") not in {"mjpeg", "png"} for x in meta["streams"]) else "audio",
                    duration=duration, streams=meta["streams"], units=1)
    if ext in OFFICE or ext == ".zip":
        with zipfile.ZipFile(file) as z:
            members = [i for i in z.infolist() if not i.is_dir()]
            result = dict(kind="archive" if ext == ".zip" else "document", units=len(members),
                          members=[], needs_review=True)
            for i in members:
                member = dict(path=i.filename, size=i.file_size)
                if ext in OFFICE and re.fullmatch(
                        r"word/document.xml|ppt/slides/slide\d+.xml|xl/sharedStrings.xml|.*\.x?html",
                        i.filename) and i.file_size < 8_000_000:
                    body = z.read(i)
                    if b"<!ENTITY" not in body.upper():
                        try:
                            member["text"] = " ".join(ElementTree.fromstring(body).itertext())
                        except ElementTree.ParseError:
                            pass
                result["members"].append(member)
            return result
    if ext in {".srt", ".rtf", ".m3u"}:
        return dict(kind="text", units=1, text=file.read_text("utf8", errors="replace"))
    if ext in {".jpg", ".png"}:
        from PIL import Image
        with Image.open(file) as im:
            im.verify()
            return dict(kind="image", units=1, width=im.width, height=im.height)
    return dict(kind="unparsed", units=0, needs_review=True)


def upload(storage, name, file, digest):
    bucket = storage._bucket()
    key = storage.object_key_for_relative(PREFIX + name)
    if not bucket.object_exists(key):
        with file.open("rb") as body:
            bucket.put_object(key, body, headers={"x-oss-object-acl": "private",
                              "x-oss-forbid-overwrite": "true", "Content-MD5": md5(file)})
    obj = bucket.get_object(key)
    try:
        received = stream_hash(obj)
        if received != digest:
            raise ValueError("OSS digest mismatch")
    finally:
        if hasattr(obj, "close"):
            obj.close()
    return PREFIX + name


def stream_hash(obj):
    h = hashlib.sha256()
    while block := obj.read(1024*1024):
        h.update(block)
    return h.hexdigest()


def md5(file):
    import base64
    with file.open("rb") as body:
        return base64.b64encode(hashlib.file_digest(body, "md5").digest()).decode()


def archive(storage, file, ext, sha):
    meta = inspect_file(file, ext)
    meta["sha256"] = sha
    packed = gzip.compress(json.dumps(meta, ensure_ascii=False).encode(), mtime=0)
    info = file.with_suffix(".json.gz")
    info.write_bytes(packed)
    mh = hashlib.sha256(packed).hexdigest()
    asset = upload(storage, "assets/" + sha + ext, file, sha)
    index = upload(storage, "metadata/" + mh + ".json.gz", info, mh)
    return (sha, asset, index, meta["kind"], meta["units"], meta.get("duration"),
            int(meta.get("needs_review", False))), meta.get("sections", [])


async def download(client, http, path, size, file):
    """Resume interrupted streams without appending a server's full 200 to a prefix."""
    import httpx
    h = hashlib.sha256()
    url = None
    retries = 0
    with file.open("wb") as body:
        while body.tell() < size:
            offset = body.tell()
            stop = min(size, offset + 8 * 1024 * 1024) - 1
            headers = {"User-Agent": "pan.baidu.com", "Accept-Encoding": "identity",
                       "Range": f"bytes={offset}-{stop}"}
            try:
                if url is None:
                    url = await client.resolve_public_url(path)
                async with http.stream("GET", url, headers=headers) as r:
                    r.raise_for_status()
                    if r.status_code == 206:
                        if r.headers.get("content-range") != f"bytes {offset}-{stop}/{size}":
                            raise ValueError("unexpected range")
                    elif r.status_code == 200 and not offset:
                        stop = size - 1
                    else:
                        raise ValueError("server cannot resume")
                    async for block in r.aiter_bytes(65536):
                        if body.tell() + len(block) > stop + 1:
                            raise ValueError("oversize")
                        body.write(block)
                        h.update(block)
                    if body.tell() != stop + 1:
                        raise httpx.ReadError("short range")
                retries = 0
            except (httpx.TransportError, httpx.HTTPStatusError):
                if retries >= 2:
                    raise
                url = None
                retries += 1
                await asyncio.sleep(2 ** retries)
    if file.stat().st_size != size:
        raise ValueError("short read")
    return h.hexdigest()

def open_library(path):
    # Search and status queries can hold long-lived read snapshots during OCR.
    db = sqlite3.connect(path, timeout=60)
    if db.execute("PRAGMA journal_mode=WAL").fetchone()[0] != "wal":
        db.close()
        raise RuntimeError("library requires WAL on local storage")
    db.execute("""CREATE TABLE IF NOT EXISTS ingest_events(
               path TEXT PRIMARY KEY, sha TEXT, bytes INTEGER, finished_at REAL,
               elapsed REAL, worker TEXT)""")
    return db


async def run(args):
    import fcntl
    import httpx
    from app.services import oss_storage as storage
    from app.services.openlist_client import OpenListClient
    os.umask(0o077)
    os.environ["OMP_THREAD_LIMIT"] = "1"
    args.work.mkdir(parents=True, exist_ok=True)
    lock = (args.work / "import.lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    if args.endpoint:
        storage.settings.oss_internal_endpoint = args.endpoint
    if storage._bucket().get_bucket_acl().acl != "private":
        raise RuntimeError("requires a private bucket")
    db = open_library(args.work / "library.sqlite")
    rows, errors = json.loads(args.inventory.read_text(encoding="utf8"))
    if errors:
        raise ValueError("incomplete snapshot")
    initialize(db, rows)
    db.execute("UPDATE sources SET status='queued' WHERE status='active'")
    db.commit()
    queue = db.execute("""SELECT path,size,ext FROM sources
        WHERE status IN ('queued','retry') AND attempts < 4
        ORDER BY attempts, CASE WHEN ext='.pdf' AND size < 3000000 THEN 0
        WHEN ext IN ('.mp3','.m4a','.wav','.pdf') THEN 1 ELSE 2 END,size,path""").fetchall()
    work = iter(queue[:args.limit] if args.limit else queue)
    gate = asyncio.Semaphore(1)
    async with httpx.AsyncClient(follow_redirects=True, timeout=httpx.Timeout(45, connect=15)) as http:
        async def worker():
            client = OpenListClient()
            for path, size, ext in work:
                started = time.monotonic()
                with db:
                    db.execute("UPDATE sources SET status='active',attempts=attempts+1 WHERE path=?", (path,))
                try:
                    with tempfile.TemporaryDirectory(dir=args.work) as temp:
                        file = Path(temp) / ("source" + ext)
                        sha = await download(client, http, args.root.rstrip("/")+"/"+path, size, file)
                        async with gate:
                            if not db.execute("SELECT 1 FROM assets WHERE sha=?", (sha,)).fetchone():
                                asset, sections = await asyncio.to_thread(archive, storage, file, ext, sha)
                                with db:
                                    db.execute("INSERT INTO assets VALUES(?,?,?,?,?,?,?)", asset)
                                    db.executemany("INSERT INTO sections VALUES(?,?,?,?)",
                                                   [(sha, i, n, title) for i, (n,title) in enumerate(sections)])
                            with db:
                                db.execute("UPDATE sources SET status='stored',sha=?,error=NULL WHERE path=?",
                                           (sha, path))
                                db.execute("INSERT OR REPLACE INTO ingest_events VALUES(?,?,?,?,?,?)",
                                           (path, sha, size, time.time(), time.monotonic()-started, "ecs"))
                except Exception as exc:
                    with db:
                        db.execute("UPDATE sources SET status='retry',error=? WHERE path=?",
                                   (type(exc).__name__, path))
                    print("retry", type(exc).__name__, flush=True)
                    await asyncio.sleep(2)
        await asyncio.gather(*(worker() for _ in range(args.workers)))
    print(db.execute("SELECT status,count(*) FROM sources GROUP BY status").fetchall())
    print(db.execute("SELECT kind,count(*),sum(units) FROM assets GROUP BY kind").fetchall())
    db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("inventory", type=Path)
    parser.add_argument("work", type=Path)
    parser.add_argument("--root", required=True)
    parser.add_argument("--endpoint")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--workers", type=int, choices=range(1, 5), default=3)
    asyncio.run(run(parser.parse_args()))
