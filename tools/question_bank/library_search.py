"""Index private Cambridge assets and produce unverified page-linked drafts.

Run with the same work directory as library_import and the PID of its batch.
No exercise is promoted to the reviewed mock exam index here.
"""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import sqlite3
import tempfile
import time
import zipfile

if __package__:
    from . import library_import as lib
else:
    import library_import as lib

SCHEMA = """
CREATE TABLE IF NOT EXISTS docs(
 sha TEXT PRIMARY KEY, kind TEXT, metadata_key TEXT, units INTEGER, status TEXT);
CREATE TABLE IF NOT EXISTS containers(
 parent TEXT, member TEXT, sha TEXT, object_key TEXT, error TEXT,
 PRIMARY KEY(parent,member));
CREATE TABLE IF NOT EXISTS errors(
 sha TEXT PRIMARY KEY, error TEXT, attempts INTEGER);
CREATE TABLE IF NOT EXISTS fragments(
 sha TEXT, ordinal INTEGER, page INTEGER, last_page INTEGER, test TEXT, part TEXT,
 kind TEXT, number INTEGER, body TEXT, status TEXT DEFAULT 'pending',
 PRIMARY KEY(sha,ordinal));
CREATE INDEX IF NOT EXISTS by_test ON fragments(sha,test,part,number);
CREATE VIRTUAL TABLE IF NOT EXISTS pages USING fts5(sha UNINDEXED,page UNINDEXED,body);
"""
LABEL = re.compile(r"^\s*(?:(?:practice|sample|mock)\s+)?(test|paper|part|unit)\s*([1-9]\d?)\b", re.I)
QUESTION = re.compile(r"^\s*(?:question\s*)?([1-9]\d?)(?:[.)、:]\s*|\s{1,})(?=\S)", re.I)
KEY = re.compile(r"^\s*(?:answer\s*keys?|参考答案|答案解析|keys?\s*$)", re.I)
PROMPT = re.compile(r"^\s*(?:write (?:an? |your |the )|articles? wanted|话题作文|邮件写作|看图说话)", re.I)


def fragments(pages):
    """Keep page spans and section boundaries. Never infer missing choices or keys."""
    test = part = ""
    kind, number, first, last = "material", None, 0, 0
    body = []
    for page, text in pages:
        for line in text.splitlines():
            if not line.strip():
                continue
            label, question = LABEL.match(line), QUESTION.match(line)
            if label or question or KEY.match(line) or PROMPT.match(line):
                if body:
                    yield first, last, test, part, kind, number, "\n".join(body)
                    body = []
                number = None
                if label:
                    title = label[1].lower() + " " + label[2]
                    if label[1].lower() in ("test", "unit"):
                        test, part = title, ""
                    else:
                        part = title
                    kind = "material"
                elif KEY.match(line):
                    kind = "key_heading"
                elif question:
                    number = int(question[1])
                    kind = "answer_candidate" if kind in ("key_heading", "answer_candidate") else "numbered"
                else:
                    kind = "prompt"
            if not body:
                first = page
            last = page
            body.append(line)
    if body:
        yield first, last, test, part, kind, number, "\n".join(body)


def index_meta(db, sha, key, meta):
    if meta["sha256"] != sha:
        raise ValueError("source hash mismatch")
    pages = [(x["page"], x["text"]) for x in meta.get("pages", [])]
    if "text" in meta:
        pages.append((1, meta["text"]))
    for i, member in enumerate(meta.get("members", []), 1):
        if member.get("text"):
            pages.append((i, member["text"]))
    with db:
        db.execute("DELETE FROM fragments WHERE sha=?", (sha,))
        if db.execute("SELECT 1 FROM docs WHERE sha=?", (sha,)).fetchone():
            db.execute("DELETE FROM pages WHERE sha=?", (sha,))
        db.executemany("INSERT INTO pages VALUES(?,?,?)", [(sha,n,t) for n,t in pages])
        db.executemany("""INSERT INTO fragments
                       (sha,ordinal,page,last_page,test,part,kind,number,body)
                       VALUES(?,?,?,?,?,?,?,?,?)""",
                       ((sha,i,*r) for i,r in enumerate(fragments(pages))))
        status = "review" if meta.get("needs_review") else "indexed"
        db.execute("INSERT OR REPLACE INTO docs VALUES(?,?,?,?,?)",
                   (sha, meta["kind"], key, meta["units"], status))
        db.execute("DELETE FROM errors WHERE sha=?", (sha,))


def get_meta(storage, key):
    data = storage.get_bytes(key)
    if not key.endswith(hashlib.sha256(data).hexdigest() + ".json.gz"):
        raise ValueError("metadata checksum")
    return json.loads(gzip.decompress(data))


def expand(db, storage, work, parent, object_key):
    with tempfile.TemporaryDirectory(dir=work) as folder:
        path = Path(folder)/"source.zip"
        obj = storage._bucket().get_object(storage.object_key_for_relative(object_key))
        h = hashlib.sha256()
        with path.open("wb") as dst:
            while data := obj.read(1024*1024):
                h.update(data)
                dst.write(data)
        if h.hexdigest() != parent:
            raise ValueError("archive checksum")
        with zipfile.ZipFile(path) as z:
            if sum(i.file_size for i in z.infolist()) > 6_000_000_000:
                raise ValueError("archive exceeds expansion budget")
            for i, info in enumerate(z.infolist()):
                if info.is_dir():
                    continue
                member = str(i) + ":" + info.filename
                if db.execute("SELECT 1 FROM containers WHERE parent=? AND member=? AND sha IS NOT NULL",
                              (parent,member)).fetchone():
                    continue
                ext = PurePosixPath(info.filename).suffix.lower()
                digest = key = error = None
                try:
                    if ext not in lib.MEDIA | lib.OFFICE | {".pdf",".jpg",".png",".srt",".rtf"}:
                        raise ValueError("unhandled extension")
                    if info.file_size > 1_000_000_000 or info.flag_bits & 1:
                        raise ValueError("large or protected member")
                    with tempfile.TemporaryDirectory(dir=folder) as tmp:
                        f = Path(tmp)/("item"+ext)
                        h = hashlib.sha256()
                        with z.open(info) as src, f.open("wb") as dst:
                            while data := src.read(1024*1024):
                                h.update(data)
                                dst.write(data)
                        asset, _ = lib.archive(storage, f, ext, h.hexdigest())
                        index_meta(db, asset[0], asset[2], get_meta(storage, asset[2]))
                        digest, key = asset[0], asset[1]
                except Exception as exc:
                    error = type(exc).__name__
                with db:
                    db.execute("INSERT OR REPLACE INTO containers VALUES(?,?,?,?,?)",
                               (parent,member,digest,key,error))


def process(src, db, storage, work):
    complete = {x[0] for x in db.execute("SELECT sha FROM docs")}
    failed = {x[0] for x in db.execute("SELECT sha FROM errors WHERE attempts>=4")}
    count = 0
    for sha,obj,key,kind in src.execute("SELECT sha,object_key,metadata_key,kind FROM assets").fetchall():
        if sha in complete or sha in failed:
            continue
        try:
            meta = get_meta(storage, key)
            if kind == "archive":
                expand(db, storage, work, sha, obj)
            index_meta(db, sha, key, meta)
        except Exception as exc:
            with db:
                db.execute("""INSERT INTO errors VALUES(?,?,1) ON CONFLICT(sha)
                           DO UPDATE SET error=excluded.error, attempts=attempts+1""",
                           (sha, type(exc).__name__))
        count += 1
    return count


def running(pid):
    stat = Path("/proc")/str(pid)/"stat"
    try:
        return stat.read_text().split(") ")[1][0] not in ("Z","X")
    except FileNotFoundError:
        return False


def main():
    from app.services import oss_storage as storage
    parser = argparse.ArgumentParser()
    parser.add_argument("work", type=Path)
    parser.add_argument("--pid", type=int, required=True)
    parser.add_argument("--endpoint", required=True)
    args = parser.parse_args()
    work = args.work
    os.umask(0o077)
    os.environ["OMP_THREAD_LIMIT"] = "1"
    storage.settings.oss_internal_endpoint = args.endpoint
    if storage._bucket().get_bucket_acl().acl != "private":
        raise ValueError("private bucket required")
    src = sqlite3.connect((work/"library.sqlite").as_uri()+"?mode=ro", uri=True, timeout=60)
    target = work/"search.sqlite"
    db = sqlite3.connect(target)
    db.executescript(SCHEMA)
    while True:
        active = running(args.pid)
        count = process(src, db, storage, work)
        if not active and not count:
            break
        time.sleep(45)
    if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
        raise ValueError("index integrity")
    db.close()
    with target.open("rb") as f:
        sha = lib.stream_hash(f)
    print(lib.upload(storage,"catalogs/search-"+sha+".sqlite",target,sha),flush=True)


if __name__ == "__main__":
    main()
