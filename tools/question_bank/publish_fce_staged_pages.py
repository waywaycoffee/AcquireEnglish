#!/usr/bin/env python3
"""Publish pre-rendered FCE page-mode sets with compare-and-swap index commit.

This companion to publish_staged_pages.py keeps the verified PET path unchanged.
FCE differences: 7 Reading/Use-of-English parts, modes 5/7/8, optional empty
listening script images, and four whole-Part listening tracks at paper level.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable, TypeVar

from cambridge_page_profiles import expected_prefix_for, validate_page_set
from publish_staged_pages import (
    PAPER_PREFIX,
    StagedPublisher,
    sha256_bytes,
)

SCHEMA = "archive-staged-fce-page-release/v1"
LEVEL = "fce"
T = TypeVar("T")


def run_with_io_retry(action: Callable[[], T], label: str, attempts: int = 4) -> T:
    """Retry idempotent OSS reads/uploads on transient transport failures."""
    last: Exception | None = None
    for attempt in range(1, attempts + 1):
        try:
            return action()
        except (TimeoutError, ConnectionError, OSError) as exc:
            last = exc
            if attempt == attempts:
                break
            delay = min(30, 3 * attempt)
            print(
                f"{label} transport failure on attempt {attempt}/{attempts}: "
                f"{type(exc).__name__}; backing off {delay}s",
                flush=True,
            )
            time.sleep(delay)
    assert last is not None
    raise last


def utc_stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def load_specs(manifest: dict) -> list[dict]:
    if manifest.get("schema") != SCHEMA:
        raise ValueError(f"unsupported FCE manifest schema: {manifest.get('schema')}")
    if manifest.get("level") != LEVEL:
        raise ValueError(f"manifest level must be {LEVEL}")
    if isinstance(manifest.get("sets"), list):
        return manifest["sets"]
    if isinstance(manifest.get("set"), dict):
        return [manifest["set"]]
    raise ValueError("manifest must contain set or sets")


def prepare_set(
    spec: dict,
    pub: StagedPublisher,
    staging: Path,
) -> tuple[dict, list[float]]:
    """Upload/read back referenced media and return the public index object."""
    if not isinstance(spec, dict):
        raise ValueError("each set must be an object")
    # Validate hashes and answer shapes before touching OSS.
    validate_page_set(spec, LEVEL)

    durations: list[float] = []
    papers = []
    for paper_index, source_paper in enumerate(spec["papers"]):
        paper = {
            "minutes": source_paper["minutes"],
            "audio": [],
            "script": [],
            "sections": [],
        }
        for section in source_paper["sections"]:
            pages = [
                run_with_io_retry(
                    lambda name=name: pub.staged_image(staging, name),
                    f"{spec['id']} image {name[:12]}",
                )
                for name in section["pages"]
            ]
            paper["sections"].append(
                {"pages": pages, "mode": section["mode"], "keys": list(section["keys"])}
            )

        if paper_index == 2:
            audio_names = []
            for name in source_paper["audio"]:
                sha = name[:-4] if name.endswith(".mp3") else name
                uploaded, duration = run_with_io_retry(
                    lambda sha=sha: pub.audio(sha),
                    f"{spec['id']} audio {sha[:12]}",
                )
                audio_names.append(uploaded)
                durations.append(duration)
            paper["audio"] = list(dict.fromkeys(audio_names))
            if len(paper["audio"]) != 4:
                raise ValueError(f"{spec['id']}: listening audio must contain 4 unique tracks")
            paper["minutes"] = max(40, int(sum(durations) // 60) + 2)
            paper["script"] = [
                run_with_io_retry(
                    lambda name=name: pub.staged_image(staging, name),
                    f"{spec['id']} script {name[:12]}",
                )
                for name in source_paper.get("script", [])
            ]
        elif source_paper.get("audio") or source_paper.get("script"):
            raise ValueError(f"{spec['id']}: only listening may contain audio/script")

        papers.append(paper)

    result = {"id": spec["id"], "name": spec["name"], "papers": papers}
    validate_page_set(result, LEVEL)
    return result, durations


def verification_summary(manifest_path: Path, spec: dict, manifest: dict) -> dict:
    evidence = manifest.get("evidence", {}) if isinstance(manifest.get("evidence"), dict) else {}
    summary = {
        "source_pdf_sha256": evidence.get("source_pdf_sha256"),
        "answer_visual_file": evidence.get("answer_visual_file"),
        "answer_crosscheck_file": evidence.get("answer_crosscheck_file"),
        "page_map_file": evidence.get("page_map_file"),
        "quality_boundary": evidence.get("quality_boundary"),
        "accepted_structured_questions": evidence.get("accepted_structured_questions", 0),
    }
    vf_name = spec.get("verification_file")
    if vf_name:
        vf = manifest_path.parent / str(vf_name)
        if vf.is_file():
            data = json.loads(vf.read_text(encoding="utf-8"))
            for key in (
                "verification",
                "counts",
                "crosscheck",
                "visual_checked_pages",
                "known_limitations",
            ):
                if key in data:
                    summary[key] = data[key]
    return {k: v for k, v in summary.items() if v is not None}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--staging-dir", required=True)
    ap.add_argument("--library", default="/var/tmp/ae-samples-y7sjkw5i/library-v1/library.sqlite")
    ap.add_argument("--work-dir", default="/var/tmp/ae-samples-y7sjkw5i/library-v1/fce_release")
    ap.add_argument("--expected-prefix-ids", default=",".join(expected_prefix_for(LEVEL)))
    ap.add_argument("--expected-new-id", default=None,
                    help="Optional guard for a single-set manifest, e.g. fce5")
    ap.add_argument("--publish", action="store_true")
    args = ap.parse_args()

    started = time.monotonic()
    manifest_path = Path(args.manifest).resolve()
    staging = Path(args.staging_dir).resolve()
    library = Path(args.library)
    work = Path(args.work_dir)
    run_dir = work / ("run-" + utc_stamp())
    backup_dir = work / "backups"
    run_dir.mkdir(parents=True, exist_ok=True)
    backup_dir.mkdir(parents=True, exist_ok=True)

    # Prevent two FCE release processes on the same ECS host from interleaving
    # OSS uploads and index CAS.  The lock is released when the process exits.
    lock_path = work / "fce_publish.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a+") as lock_file:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        specs = load_specs(manifest)
        if args.expected_new_id:
            if len(specs) != 1 or specs[0].get("id") != args.expected_new_id:
                raise ValueError("--expected-new-id requires exactly that one manifest set")

        pub = StagedPublisher(library, work / "audio-cache", args.publish)
        built = []
        duration_map: dict[str, list[float]] = {}
        for spec in specs:
            set_started = time.monotonic()
            public_set, durations = prepare_set(spec, pub, staging)
            duration_map[public_set["id"]] = [round(x, 3) for x in durations]
            built.append((spec, public_set, time.monotonic() - set_started))

        index_rel = PAPER_PREFIX + f"{LEVEL}.json"
        current = run_with_io_retry(
            lambda: pub.storage.get_bytes(index_rel), "read current fce index"
        )
        before_sha = sha256_bytes(current)
        (run_dir / f"{LEVEL}.before.json").write_bytes(current)
        index = json.loads(current)
        if index.get("level") != LEVEL or index.get("schema") != 1 or not isinstance(index.get("sets"), list):
            raise ValueError("current fce index shape invalid")

        expected_prefix = [x.strip() for x in args.expected_prefix_ids.split(",") if x.strip()]
        existing_ids = [s.get("id") for s in index["sets"]]
        if existing_ids[: len(expected_prefix)] != expected_prefix:
            raise ValueError(f"unexpected fce index prefix: {existing_ids}")
        if len(existing_ids) != len(set(existing_ids)):
            raise ValueError("duplicate existing set ids")

        by_id = {s["id"]: s for s in index["sets"]}
        timings: dict[str, dict] = {}
        evidence_rows = []
        for spec, public_set, elapsed in built:
            sid = public_set["id"]
            timings[sid] = {"elapsed_sec": round(elapsed, 3)}
            if sid in by_id:
                if json.dumps(by_id[sid], sort_keys=True, ensure_ascii=False) != json.dumps(
                    public_set, sort_keys=True, ensure_ascii=False
                ):
                    (run_dir / f"{sid}.conflict.json").write_text(
                        json.dumps(by_id[sid], ensure_ascii=False, indent=2), encoding="utf-8"
                    )
                    raise ValueError(f"{sid} exists with different content")
                print("existing identical set", sid, flush=True)
            else:
                index["sets"].append(public_set)

            evidence_rows.append({
                "id": sid,
                "name": public_set["name"],
                "audio_duration_sec": duration_map[sid],
                "elapsed_sec": round(elapsed, 3),
                "verification": verification_summary(manifest_path, spec, manifest),
            })

        result_ids = [s["id"] for s in index["sets"]]
        if len(result_ids) != len(set(result_ids)):
            raise ValueError("duplicate result set ids")

        body = json.dumps(index, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        candidate_sha = sha256_bytes(body)
        (run_dir / f"{LEVEL}.candidate.json").write_bytes(body)

        report = {
            "publish": args.publish,
            "level": LEVEL,
            "before_index_sha256": before_sha,
            "candidate_index_sha256": candidate_sha,
            "existing_set_ids": existing_ids,
            "result_set_ids": result_ids,
            "media": pub.stats,
            "timing": {"total_elapsed_sec": round(time.monotonic() - started, 3), "sets": timings},
            "sets": evidence_rows,
            "created_at": utc_stamp(),
            "index_status": "dry_run",
        }

        if args.publish:
            latest = run_with_io_retry(
                lambda: pub.storage.get_bytes(index_rel), "CAS latest fce index"
            )
            if sha256_bytes(latest) != before_sha:
                (run_dir / f"{LEVEL}.concurrent.json").write_bytes(latest)
                raise RuntimeError("fce index changed between build and commit; CAS aborted")

            backup_path = backup_dir / f"{LEVEL}-{before_sha[:12]}-{utc_stamp()}.json"
            backup_path.write_bytes(current)
            report["backup_index"] = backup_path.name

            bucket = pub.storage._bucket()
            key = pub.storage.object_key_for_relative(index_rel)
            run_with_io_retry(
                lambda: bucket.put_object(
                    key,
                    body,
                    headers={"Content-Type": "application/json", "Cache-Control": "no-cache"},
                ),
                "commit fce index",
            )
            readback = run_with_io_retry(
                lambda: pub.storage.get_bytes(index_rel), "read back fce index"
            )
            if readback != body:
                raise RuntimeError("final fce index readback mismatch")
            report["after_index_sha256"] = sha256_bytes(readback)
            report["index_status"] = "published"

        report_path = run_dir / "release_report.json"
        report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        (work / "latest-report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        print(json.dumps(report, ensure_ascii=False, indent=2))
        print("REPORT", report_path)
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
