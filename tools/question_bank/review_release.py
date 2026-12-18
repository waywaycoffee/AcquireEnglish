"""Build a separate, verified page-based release from frozen live indexes.

python -m tools.question_bank.review_release SAMPLES RECORDS BASELINES NEW_DIR
Each baseline-LEVEL.json must come from the target bucket. No raw OCR text is
rendered into exercises. The draft OCR database remains untouched for editing.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sqlite3
import sys

from . import items, validate


def sha(data):
    return hashlib.sha256(data).hexdigest()


def verify_part(r, section, audio):
    problems = items.validate_record(r, strict=True)
    if problems or r["proofread"]["status"] != "passed":
        raise ValueError(("unverified", problems))
    src = r["source"]
    if not src["pages"] or any(it["page"] not in src["pages"] for it in r["items"]):
        raise ValueError("missing original page")
    if section["mode"] < 0:
        task = r["items"][0]["subjective"]
        section["keys"] = [task["requirement"]]
        return
    for it, key in zip(r["items"], section["keys"], strict=True):
        if {x.strip().casefold() for x in key.split("/")} != {
                x.strip().casefold() for x in it["accepted"]}:
            raise ValueError("answer mismatch")
        track = r.get("shared_audio") or it.get("audio")
        if track and track["sha256"] + ".mp3" not in audio:
            raise ValueError("wrong listening track")


def stage(samples, records, baselines, dest):
    import pymupdf
    dest.mkdir(exist_ok=False, parents=True)
    by_hash = {sha(f.read_bytes()): f for f in samples.glob("*.pdf")}
    verified = items.load_records(records)
    db = sqlite3.connect(dest / "review.sqlite")
    db.executescript("""
        CREATE TABLE parts(code TEXT, paper INTEGER, part INTEGER, evidence TEXT,
                           PRIMARY KEY(code,paper,part));
        CREATE TABLE tasks(code TEXT, paper INTEGER, part INTEGER, position INTEGER,
                           printed_number INTEGER, page INTEGER, entry TEXT,
                           PRIMARY KEY(code,paper,part,position));
    """)

    def render(digest, numbers):
        pages = []
        with pymupdf.open(by_hash[digest]) as doc:
            for n in numbers:
                if not 1 <= n <= len(doc):
                    raise ValueError("page outside document")
                page = doc[n-1]
                scale = 1400 / page.rect.width
                pix = page.get_pixmap(matrix=pymupdf.Matrix(scale, scale), alpha=False)
                data = pix.tobytes("jpeg", jpg_quality=83)
                filename = sha(data) + ".jpg"
                (dest / filename).write_bytes(data)
                pages.append(filename)
        return pages

    for level in ("ket", "pet", "fce"):
        baseline = (baselines / f"baseline-{level}.json").read_bytes()
        index = json.loads(baseline)
        for exam in index["sets"]:
            code = exam["id"]
            for b, paper in enumerate(exam["papers"], 1):
                for a, section in enumerate(paper["sections"], 1):
                    r = verified.pop((code, b, a))
                    if r["level"] != level:
                        raise ValueError("wrong level")
                    verify_part(r, section, paper["audio"])
                    src = r["source"]
                    if src["sha256"] not in by_hash or src["answer_sha256"] not in by_hash:
                        raise ValueError("missing source or key")
                    if section["mode"] < 0:
                        pages = render(src["sha256"], src["pages"])
                        visual = r["items"][0]["subjective"].get("visual")
                        if visual:
                            pages = render(visual["sha256"], visual["pages"]) + pages
                        examiner = r["items"][0]["subjective"].get("examiner")
                        if examiner and examiner["sha256"] != src["sha256"]:
                            pages += render(examiner["sha256"], examiner["pages"])
                        section["pages"] = pages
                    else:
                        section["pages"] = render(src["sha256"], src["pages"])
                    db.execute("INSERT INTO parts VALUES(?,?,?,?)",
                               (code,b,a,json.dumps(r, ensure_ascii=False)))
                    for it in r["items"]:
                        db.execute("INSERT INTO tasks VALUES(?,?,?,?,?,?,?)",
                                   (code,b,a,it["number"],it.get("printed_number"),it["page"],
                                    json.dumps(it, ensure_ascii=False)))
        result = validate.validate_index(level, index, mode="published", expect_sets=len(index["sets"]))
        if not result.passed:
            raise ValueError(result.errors[:3])
        (dest / f"{level}.json").write_text(json.dumps(index, ensure_ascii=False), encoding="utf8")
        print(level, len(index["sets"]), result.objective_questions, sha(baseline))
    if verified:
        raise ValueError("unpublished records in release scope")
    db.commit()
    if db.execute("pragma integrity_check").fetchone() != ("ok",):
        raise ValueError("bad database")
    db.close()


if __name__ == "__main__":
    stage(*map(Path, sys.argv[1:]))
