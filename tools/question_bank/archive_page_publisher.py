#!/usr/bin/env python3
"""Publish verified archive-priority PET page sets (pet8/pet9) to OSS.

Read-only with respect to library.sqlite. Media is fetched through the existing
private OSS relative keys, rendered one page at a time, uploaded under the
public paper prefix, and read back by SHA-256. The PET level index is written
last only when its pre-write bytes still match the snapshot read at start.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import shutil
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path

PAPER_PREFIX = "exam/cambridge/papers/v1/"
LIBRARY = "/var/tmp/ae-samples-y7sjkw5i/library-v1/library.sqlite"
WORK = Path("/var/tmp/ae-samples-y7sjkw5i/library-v1/priority_release")

SECTION_COUNTS = {"reading": 6, "writing": 2, "listening": 4, "speaking": 4}
EXPECTED_KEY_COUNTS = {
    "reading": [5, 5, 5, 5, 6, 6],
    "writing": [1, 1],
    "listening": [7, 6, 6, 6],
    "speaking": [1, 1, 1, 1],
}
EXPECTED_MODES = {
    "reading": [3, 8, 4, 8, 4, 0],
    "writing": [-1, -1],
    "listening": [3, 3, 0, 3],
    "speaking": [-2, -2, -2, -2],
}
CHOICE_WIDTH = {3: "ABC", 4: "ABCD", 8: "ABCDEFGH"}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def db_asset(sha: str) -> dict:
    con = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    try:
        row = con.execute(
            "SELECT sha,object_key,metadata_key,duration,units,kind FROM assets WHERE sha=?",
            (sha,),
        ).fetchone()
        if row is None:
            raise RuntimeError(f"asset missing in library: {sha[:12]}")
        d = dict(row)
        if not d.get("object_key") or not d.get("metadata_key"):
            raise RuntimeError(f"asset OSS readback incomplete: {sha[:12]}")
        return d
    finally:
        con.close()


def available_mb() -> float:
    try:
        with open("/proc/meminfo", encoding="ascii") as f:
            values = {}
            for line in f:
                k, _, v = line.partition(":")
                values[k] = int(v.strip().split()[0])
        return (values.get("MemAvailable", 0)) / 1024
    except OSError:
        return 9999.0


def wait_memory(min_mb: int = 180, timeout_s: int = 600) -> None:
    deadline = time.monotonic() + timeout_s
    while available_mb() < min_mb and time.monotonic() < deadline:
        print(f"memory low {available_mb():.0f}MiB; waiting", flush=True)
        time.sleep(15)
    if available_mb() < min_mb:
        raise RuntimeError("memory remained below threshold")


class Publisher:
    def __init__(self, publish: bool):
        from app.services import oss_storage
        self.storage = oss_storage
        self.publish = publish
        self.cache = WORK / "cache"
        self.render_cache: dict[tuple[str, int], str] = {}
        self.stats = {
            "images_total": 0, "images_uploaded": 0, "images_existing": 0,
            "audio_total": 0, "audio_uploaded": 0, "audio_existing": 0,
            "bytes": 0, "readback": 0,
        }
        self.cache.mkdir(parents=True, exist_ok=True)

    def fetch(self, sha: str, ext: str) -> tuple[Path, dict]:
        asset = db_asset(sha)
        path = self.cache / f"{sha}.{ext}"
        if not path.exists() or sha256_file(path) != sha:
            tmp = path.with_suffix(path.suffix + ".tmp")
            obj = self.storage.open_object_stream(asset["object_key"])
            h = hashlib.sha256()
            with tmp.open("wb") as out:
                while True:
                    block = obj.read(1024 * 1024)
                    if not block:
                        break
                    h.update(block)
                    out.write(block)
            close = getattr(obj, "close", None)
            if callable(close):
                close()
            if h.hexdigest() != sha:
                tmp.unlink(missing_ok=True)
                raise RuntimeError(f"download digest mismatch {sha[:12]}")
            tmp.replace(path)
        return path, asset

    def media(self, data: bytes, ext: str, content_type: str) -> str:
        name = f"{sha256_bytes(data)}.{ext}"
        rel = PAPER_PREFIX + name
        self.stats["bytes"] += len(data)
        if self.publish:
            existed = self.storage.object_exists(rel)
            if not existed:
                self.storage.put_bytes(rel, data, content_type=content_type)
            got = self.storage.get_bytes(rel)
            if got != data or sha256_bytes(got) != name.split(".")[0]:
                raise RuntimeError(f"paper media readback mismatch {name[:12]}")
            self.stats["readback"] += 1
            if ext == "jpg":
                self.stats["images_total"] += 1
                if existed:
                    self.stats["images_existing"] += 1
                else:
                    self.stats["images_uploaded"] += 1
            else:
                self.stats["audio_total"] += 1
                if existed:
                    self.stats["audio_existing"] += 1
                else:
                    self.stats["audio_uploaded"] += 1
        else:
            if ext == "jpg":
                self.stats["images_total"] += 1
            else:
                self.stats["audio_total"] += 1
        return name

    def page_image(self, pdf_sha: str, page_no: int, ext: str = "pdf") -> str:
        key = (pdf_sha, page_no)
        if key in self.render_cache:
            return self.render_cache[key]
        wait_memory()
        pdf_path, _ = self.fetch(pdf_sha, ext)
        import pymupdf
        with pymupdf.open(pdf_path) as doc:
            if not 1 <= page_no <= len(doc):
                raise ValueError(f"{pdf_sha[:12]} page {page_no} outside {len(doc)}")
            page = doc[page_no - 1]
            scale = 1400 / page.rect.width
            pix = page.get_pixmap(matrix=pymupdf.Matrix(scale, scale), alpha=False)
            data = pix.tobytes("jpeg", jpg_quality=83)
        name = self.media(data, "jpg", "image/jpeg")
        self.render_cache[key] = name
        return name

    def audio_file(self, sha: str) -> tuple[str, float]:
        path, asset = self.fetch(sha, "mp3")
        duration = float(asset.get("duration") or 0)
        if duration <= 0:
            from mutagen.mp3 import MP3
            duration = float(MP3(path).info.length)
        data = path.read_bytes()
        return self.media(data, "mp3", "audio/mpeg"), duration


def validate_built_set(s: dict) -> None:
    if len(s["papers"]) != 4:
        raise ValueError("PET set must have 4 papers")
    for paper_index, (paper, role) in enumerate(zip(s["papers"], SECTION_COUNTS), 1):
        sections = paper["sections"]
        if len(sections) != SECTION_COUNTS[role]:
            raise ValueError(f"{s['id']} paper{paper_index} {role}: section count")
        if not isinstance(paper["minutes"], int) or paper["minutes"] <= 0:
            raise ValueError("bad minutes")
        for i, sec in enumerate(sections):
            if sec["mode"] != EXPECTED_MODES[role][i]:
                raise ValueError(f"{s['id']} {role} P{i+1} mode")
            expected = EXPECTED_KEY_COUNTS[role][i]
            if len(sec["keys"]) != expected:
                raise ValueError(f"{s['id']} {role} P{i+1} keys {len(sec['keys'])} != {expected}")
            if not sec["pages"]:
                raise ValueError(f"{s['id']} {role} P{i+1} no pages")
            for page in sec["pages"]:
                if not (len(page) == 68 and page.endswith(".jpg")):
                    raise ValueError(f"bad page media {page!r}")
            mode = sec["mode"]
            if mode > 0:
                width = CHOICE_WIDTH.get(mode)
                if width is None:
                    raise ValueError(f"unsupported choice mode {mode}")
                for q, key in enumerate(sec["keys"], 1):
                    if len(key) != 1 or key not in width:
                        raise ValueError(f"{s['id']} {role} P{i+1} q{q} bad choice {key!r}")
            else:
                if any(not str(k).strip() for k in sec["keys"]):
                    raise ValueError("empty subjective/gap key")
    listening = s["papers"][2]
    if len(listening["audio"]) != 4:
        raise ValueError("listening audio count")
    if len(listening["script"]) != 13:
        raise ValueError("listening script page count")


def build_set(spec: dict, pub: Publisher) -> dict:
    main_sha = spec["main_sha256"]
    visual_sha = spec["visual_sha256"]
    # Preflight every source asset before rendering.
    pub.fetch(main_sha, "pdf")
    pub.fetch(visual_sha, "pdf")
    for sha in spec["audio_sha256"]:
        pub.fetch(sha, "mp3")

    papers = []
    durations: list[float] = []
    for role, minutes in [("reading", 45), ("writing", 45), ("listening", 30), ("speaking", 12)]:
        paper = {"minutes": minutes, "audio": [], "script": [], "sections": []}
        for sec in spec["sections"][role]:
            pages = []
            if sec.get("visual_pages"):
                for n in sec["visual_pages"]:
                    pages.append(pub.page_image(visual_sha, n))
            for n in sec["pages"]:
                pages.append(pub.page_image(main_sha, n))
            paper["sections"].append({
                "pages": pages,
                "mode": sec["mode"],
                "keys": list(sec["keys"]),
            })
            if role == "listening" and sec.get("audio_sha256"):
                audio_name, duration = pub.audio_file(sec["audio_sha256"])
                if audio_name not in paper["audio"]:
                    paper["audio"].append(audio_name)
                durations.append(duration)
        if role == "listening":
            if len(paper["audio"]) != 4:
                raise ValueError("listening audio order incomplete")
            paper["minutes"] = max(30, int(sum(durations) // 60) + 2)
            paper["script"] = [pub.page_image(main_sha, n) for n in spec["script_pages"]]
        papers.append(paper)

    result = {"id": spec["set_id"], "name": spec["name"], "papers": papers}
    validate_built_set(result)
    result["_release_evidence"] = {
        "test_no": spec["test_no"],
        "main_sha256": main_sha,
        "visual_sha256": visual_sha,
        "audio_sha256": spec["audio_sha256"],
        "objective_questions": spec["counts"]["objective"],
        "subjective_tasks": spec["counts"]["subjective"],
        "answer_source": "pet_review.sqlite answer_candidates; original-key checked; candidate-only until page/media release gate",
        "audio_duration_sec": [round(x, 3) for x in durations],
    }
    return result


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--publish", action="store_true")
    args = ap.parse_args()

    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    if manifest.get("schema") != "archive-priority-pet-page-release/v1":
        raise ValueError("unsupported manifest schema")
    run_dir = WORK / ("run-" + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ"))
    run_dir.mkdir(parents=True, exist_ok=True)

    pub = Publisher(publish=args.publish)
    built = [build_set(s, pub) for s in manifest["sets"]]

    index_rel = PAPER_PREFIX + "pet.json"
    current = pub.storage.get_bytes(index_rel)
    before_sha = sha256_bytes(current)
    (run_dir / "pet.before.json").write_bytes(current)
    index = json.loads(current)
    if index.get("level") != "pet" or index.get("schema") != 1:
        raise ValueError("current PET index shape invalid")
    expected_existing = ["pet"] + [f"pet{i}" for i in range(2, 8)]
    existing_ids = [s.get("id") for s in index.get("sets", [])]
    if len(existing_ids) < 7 or existing_ids[:7] != expected_existing:
        raise ValueError(f"unexpected existing set ids: {existing_ids}")

    by_id = {s["id"]: s for s in index["sets"]}
    for new_set in built:
        public_set = {k: v for k, v in new_set.items() if not k.startswith("_")}
        if new_set["id"] in by_id:
            if json.dumps(by_id[new_set["id"]], sort_keys=True, ensure_ascii=False) != \
                    json.dumps(public_set, sort_keys=True, ensure_ascii=False):
                raise ValueError(f"{new_set['id']} already exists with different content; blocked")
            print("existing identical set", new_set["id"], flush=True)
        else:
            index["sets"].append(public_set)

    if len(index["sets"]) != 9:
        raise ValueError(f"expected 9 sets after append, got {len(index['sets'])}")
    body = json.dumps(index, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    after_build_sha = sha256_bytes(body)
    (run_dir / "pet.candidate.json").write_bytes(body)

    report = {
        "publish": args.publish,
        "before_index_sha256": before_sha,
        "candidate_index_sha256": after_build_sha,
        "existing_set_ids": existing_ids,
        "result_set_ids": [s["id"] for s in index["sets"]],
        "media": pub.stats,
        "sets": [{k: v for k, v in s.items() if k != "papers"} | s["_release_evidence"] for s in built],
        "created_at": datetime.now(timezone.utc).isoformat(),
    }

    if args.publish:
        # Concurrency guard: no other PET index writer should have committed.
        latest = pub.storage.get_bytes(index_rel)
        if sha256_bytes(latest) != before_sha:
            (run_dir / "pet.concurrent.json").write_bytes(latest)
            raise RuntimeError("PET index changed after initial read; aborting before overwrite")
        bucket = pub.storage._bucket()
        key = pub.storage.object_key_for_relative(index_rel)
        bucket.put_object(
            key, body,
            headers={"Content-Type": "application/json", "Cache-Control": "no-cache"},
        )
        readback = pub.storage.get_bytes(index_rel)
        if readback != body:
            raise RuntimeError("PET index final readback mismatch")
        report["after_index_sha256"] = sha256_bytes(readback)
        report["index_status"] = "published"
    else:
        report["index_status"] = "dry_run"

    report_path = run_dir / "release_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    latest_link = WORK / "latest-report.json"
    latest_link.write_text(report_path.read_text(encoding="utf-8"), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    print("REPORT", report_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
