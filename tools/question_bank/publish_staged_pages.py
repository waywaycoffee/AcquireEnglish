#!/usr/bin/env python3
"""Publish pre-rendered Cambridge page-mode sets to private OSS + public index.

This is the low-memory companion to archive_page_publisher.py: page JPEGs are
rendered and hash-named on Windows, transferred as a staging directory, then
uploaded here. Audio is still streamed from the existing library object store.

The level index is updated last with compare-and-swap against the bytes read at
start and again immediately before commit. The script never copies long-lived
credentials into the manifest and never prints environment values.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path

PAPER_PREFIX = "exam/cambridge/papers/v1/"
DEFAULT_LIBRARY = "/var/tmp/ae-samples-y7sjkw5i/library-v1/library.sqlite"
DEFAULT_WORK = "/var/tmp/ae-samples-y7sjkw5i/library-v1/staged_release"
CHOICE_WIDTH = {3: "ABC", 4: "ABCD", 8: "ABCDEFGH"}
ROLE_SECTION_COUNTS = {"reading": 6, "writing": 2, "listening": 4, "speaking": 4}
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


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def available_mb() -> float:
    try:
        with open("/proc/meminfo", encoding="ascii") as f:
            for line in f:
                if line.startswith("MemAvailable:"):
                    return int(line.split()[1]) / 1024
    except OSError:
        pass
    return 9999.0


def wait_memory(min_mb: int = 160, timeout_s: int = 900) -> None:
    deadline = time.monotonic() + timeout_s
    last = available_mb()
    while last < min_mb and time.monotonic() < deadline:
        print(f"memory low {last:.0f}MiB; backing off without killing processes", flush=True)
        time.sleep(20)
        last = available_mb()
    if last < min_mb:
        raise RuntimeError(f"memory remained below {min_mb}MiB: {last:.0f}")


class StagedPublisher:
    def __init__(self, library: Path, cache: Path, publish: bool):
        from app.services import oss_storage
        self.storage = oss_storage
        self.library = library
        self.cache = cache
        self.publish = publish
        self.cache.mkdir(parents=True, exist_ok=True)
        self.verified_images: set[str] = set()
        self.audio_duration: dict[str, float] = {}
        self.stats = {
            "images_total": 0, "images_uploaded": 0, "images_existing": 0,
            "audio_total": 0, "audio_uploaded": 0, "audio_existing": 0,
            "audio_bytes": 0, "images_bytes": 0, "readback_objects": 0,
        }

    def asset(self, sha: str) -> dict:
        con = sqlite3.connect(f"file:{self.library}?mode=ro", uri=True)
        con.row_factory = sqlite3.Row
        try:
            row = con.execute(
                "SELECT sha,object_key,metadata_key,duration,units,kind "
                "FROM assets WHERE sha=?", (sha,)).fetchone()
            if row is None:
                raise RuntimeError(f"library asset missing: {sha[:12]}")
            d = dict(row)
            if d.get("kind") != "audio" or not d.get("object_key"):
                raise RuntimeError(f"not a readable audio asset: {sha[:12]}")
            return d
        finally:
            con.close()

    def upload_verified(self, data: bytes, name: str, content_type: str, kind: str) -> str:
        expected = name.split(".", 1)[0]
        actual = sha256_bytes(data)
        if actual != expected:
            raise RuntimeError(f"staged/content hash mismatch for {name}: {actual[:12]}")
        rel = PAPER_PREFIX + name
        self.stats[f"{kind}_bytes"] += len(data)
        if self.publish:
            existed = self.storage.object_exists(rel)
            if not existed:
                wait_memory()
                self.storage.put_bytes(rel, data, content_type=content_type)
            got = self.storage.get_bytes(rel)
            if got != data or sha256_bytes(got) != expected:
                raise RuntimeError(f"OSS readback mismatch: {name}")
            self.stats["readback_objects"] += 1
            self.stats[f"{kind}_total"] += 1
            self.stats[f"{kind}_{'existing' if existed else 'uploaded'}"] += 1
        else:
            self.stats[f"{kind}_total"] += 1
        return name

    def staged_image(self, staging: Path, name: str) -> str:
        if name in self.verified_images:
            return name
        if not (len(name) == 68 and name.endswith(".jpg")):
            raise ValueError(f"bad staged image name: {name!r}")
        path = staging / name
        if not path.is_file():
            raise FileNotFoundError(path)
        if sha256_file(path) != name[:-4]:
            raise RuntimeError(f"staged image digest mismatch: {name}")
        result = self.upload_verified(path.read_bytes(), name, "image/jpeg", "images")
        self.verified_images.add(name)
        return result

    def audio(self, sha: str) -> tuple[str, float]:
        if sha in self.audio_duration:
            return f"{sha}.mp3", self.audio_duration[sha]
        info = self.asset(sha)
        path = self.cache / f"{sha}.mp3"
        if not path.exists() or sha256_file(path) != sha:
            wait_memory()
            tmp = path.with_suffix(".mp3.tmp")
            obj = self.storage.open_object_stream(info["object_key"])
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
                raise RuntimeError(f"audio source digest mismatch: {sha[:12]}")
            tmp.replace(path)
        duration = float(info.get("duration") or 0)
        if duration <= 0:
            from mutagen.mp3 import MP3
            duration = float(MP3(path).info.length)
        name = self.upload_verified(
            path.read_bytes(), f"{sha}.mp3", "audio/mpeg", "audio")
        self.audio_duration[sha] = duration
        return name, duration


def validate_public_set(s: dict, expected_script_pages: int) -> None:
    if set(s) != {"id", "name", "papers"}:
        raise ValueError(f"public set has unexpected keys: {sorted(s)}")
    if len(s["papers"]) != 4:
        raise ValueError("PET set must contain reading/writing/listening/speaking")
    for role, paper in zip(("reading", "writing", "listening", "speaking"), s["papers"]):
        if len(paper["sections"]) != ROLE_SECTION_COUNTS[role]:
            raise ValueError(f"{s['id']} {role}: section count")
        if not isinstance(paper["minutes"], int) or paper["minutes"] <= 0:
            raise ValueError(f"{s['id']} {role}: bad minutes")
        for i, sec in enumerate(paper["sections"]):
            if sec["mode"] != EXPECTED_MODES[role][i]:
                raise ValueError(f"{s['id']} {role} P{i+1}: mode mismatch")
            if len(sec["keys"]) != EXPECTED_KEY_COUNTS[role][i]:
                raise ValueError(f"{s['id']} {role} P{i+1}: key count")
            if not sec["pages"]:
                raise ValueError(f"{s['id']} {role} P{i+1}: empty pages")
            for name in sec["pages"]:
                if not (isinstance(name, str) and len(name) == 68 and name.endswith(".jpg")):
                    raise ValueError(f"bad page media name: {name!r}")
            if sec["mode"] > 0:
                width = CHOICE_WIDTH[sec["mode"]]
                for q, key in enumerate(sec["keys"], 1):
                    if not (isinstance(key, str) and len(key) == 1 and key in width):
                        raise ValueError(f"{s['id']} {role} P{i+1} Q{q}: bad choice {key!r}")
            elif any(not str(k).strip() for k in sec["keys"]):
                raise ValueError(f"{s['id']} {role} P{i+1}: empty key")
    listening = s["papers"][2]
    if len(listening["audio"]) != 4 or len(set(listening["audio"])) != 4:
        raise ValueError("listening must contain four unique Part audio files")
    if not (1 <= len(listening["script"]) <= expected_script_pages):
        raise ValueError("unexpected listening script page count")


def build_set(spec: dict, pub: StagedPublisher, staging: Path) -> tuple[dict, list[float]]:
    durations: list[float] = []
    papers = []
    for role, minutes in (("reading", 45), ("writing", 45), ("listening", 30), ("speaking", 12)):
        paper = {"minutes": minutes, "audio": [], "script": [], "sections": []}
        for sec in spec["sections"][role]:
            pages = [pub.staged_image(staging, name) for name in sec["pages"]]
            out_sec = {"pages": pages, "mode": sec["mode"], "keys": list(sec["keys"])}
            paper["sections"].append(out_sec)
            if role == "listening" and sec.get("audio_sha256"):
                audio, duration = pub.audio(sec["audio_sha256"])
                if audio not in paper["audio"]:
                    paper["audio"].append(audio)
                durations.append(duration)
        if role == "listening":
            if len(paper["audio"]) != 4:
                raise ValueError("listening Part1-4 audio incomplete")
            paper["minutes"] = max(30, int(sum(durations) // 60) + 2)
            paper["script"] = [pub.staged_image(staging, n) for n in spec["script_pages"]]
        papers.append(paper)
    result = {"id": spec["id"], "name": spec["name"], "papers": papers}
    validate_public_set(result, len(spec["script_pages"]))
    return result, durations


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--staging-dir", required=True)
    ap.add_argument("--library", default=DEFAULT_LIBRARY)
    ap.add_argument("--work-dir", default=DEFAULT_WORK)
    ap.add_argument("--level", default="pet")
    ap.add_argument("--expected-prefix-ids", default="pet,pet2,pet3,pet4,pet5,pet6,pet7,pet8,pet9")
    ap.add_argument("--publish", action="store_true")
    args = ap.parse_args()

    started = time.monotonic()
    manifest_path = Path(args.manifest).resolve()
    staging = Path(args.staging_dir).resolve()
    library = Path(args.library)
    work = Path(args.work_dir)
    run_dir = work / ("run-" + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ"))
    run_dir.mkdir(parents=True, exist_ok=True)

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("schema") != "archive-staged-pet-page-release/v2":
        raise ValueError(f"unsupported schema: {manifest.get('schema')}")
    if args.level != "pet":
        raise ValueError("this staged publisher currently validates PET only")

    pub = StagedPublisher(library, work / "audio-cache", args.publish)
    built = []
    duration_map = {}
    for spec in manifest["sets"]:
        set_started = time.monotonic()
        public_set, durations = build_set(spec, pub, staging)
        duration_map[spec["id"]] = [round(x, 3) for x in durations]
        built.append((spec, public_set, time.monotonic() - set_started))

    index_rel = PAPER_PREFIX + f"{args.level}.json"
    current = pub.storage.get_bytes(index_rel)
    before_sha = sha256_bytes(current)
    (run_dir / f"{args.level}.before.json").write_bytes(current)
    index = json.loads(current)
    if index.get("level") != args.level or index.get("schema") != 1 or not isinstance(index.get("sets"), list):
        raise ValueError("current index shape invalid")

    expected_prefix = [x.strip() for x in args.expected_prefix_ids.split(",") if x.strip()]
    existing_ids = [s.get("id") for s in index["sets"]]
    if existing_ids[:len(expected_prefix)] != expected_prefix:
        raise ValueError(f"unexpected index prefix: {existing_ids}")
    if len(existing_ids) != len(set(existing_ids)):
        raise ValueError("duplicate existing set ids")

    by_id = {s["id"]: s for s in index["sets"]}
    set_timings = {}
    for spec, public_set, elapsed in built:
        set_timings[public_set["id"]] = {"elapsed_sec": round(elapsed, 3)}
        if public_set["id"] in by_id:
            if json.dumps(by_id[public_set["id"]], sort_keys=True, ensure_ascii=False) != \
                    json.dumps(public_set, sort_keys=True, ensure_ascii=False):
                (run_dir / f"{public_set['id']}.conflict.json").write_text(
                    json.dumps(by_id[public_set["id"]], ensure_ascii=False, indent=2), encoding="utf-8")
                raise ValueError(f"{public_set['id']} exists with different content")
            print("existing identical set", public_set["id"], flush=True)
        else:
            index["sets"].append(public_set)

    result_ids = [s["id"] for s in index["sets"]]
    if len(result_ids) != len(set(result_ids)):
        raise ValueError("duplicate result set ids")
    body = json.dumps(index, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    candidate_sha = sha256_bytes(body)
    (run_dir / f"{args.level}.candidate.json").write_bytes(body)

    evidence = []
    for spec, _, elapsed in built:
        verification = {}
        vf = manifest_path.parent / spec.get("verification_file", "")
        if spec.get("verification_file") and vf.is_file():
            verification = json.loads(vf.read_text(encoding="utf-8"))
        evidence.append({
            "id": spec["id"],
            "name": spec["name"],
            "main_sha256": spec["main_sha256"],
            "visual_sha256": spec["visual_sha256"],
            "audio_sha256": spec["audio_sha256"],
            "counts": spec.get("counts", {}),
            "audio_duration_sec": duration_map[spec["id"]],
            "elapsed_sec": round(elapsed, 3),
            "release_evidence": spec.get("release_evidence", {}),
            "verification_summary": {
                k: verification.get(k) for k in (
                    "answer_pages", "visual_check", "explanation_visual_check",
                    "explanation_sequence", "answer_page_ocr_missing",
                    "explanation_support_missing", "boundary")
            } if verification else {},
        })

    report = {
        "publish": args.publish,
        "level": args.level,
        "before_index_sha256": before_sha,
        "candidate_index_sha256": candidate_sha,
        "existing_set_ids": existing_ids,
        "result_set_ids": result_ids,
        "media": pub.stats,
        "timing": {"total_elapsed_sec": round(time.monotonic() - started, 3), "sets": set_timings},
        "sets": evidence,
        "created_at": datetime.now(timezone.utc).isoformat(),
    }

    if args.publish:
        latest = pub.storage.get_bytes(index_rel)
        if sha256_bytes(latest) != before_sha:
            (run_dir / f"{args.level}.concurrent.json").write_bytes(latest)
            raise RuntimeError("index changed between build and commit; CAS aborted")
        bucket = pub.storage._bucket()
        key = pub.storage.object_key_for_relative(index_rel)
        bucket.put_object(key, body, headers={
            "Content-Type": "application/json", "Cache-Control": "no-cache"})
        readback = pub.storage.get_bytes(index_rel)
        if readback != body:
            raise RuntimeError("final index readback mismatch")
        report["after_index_sha256"] = sha256_bytes(readback)
        report["index_status"] = "published"
    else:
        report["index_status"] = "dry_run"

    report_path = run_dir / "release_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    (work / "latest-report.json").write_text(report_path.read_text(encoding="utf-8"), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    print("REPORT", report_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
