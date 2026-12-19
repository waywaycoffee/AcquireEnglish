#!/usr/bin/env python3
"""Publish pre-rendered KET page-mode sets with CAS index commits."""
from __future__ import annotations

import argparse
import fcntl
import json
import time
from datetime import datetime, timezone
from pathlib import Path

from cambridge_page_profiles import expected_prefix_for, validate_page_set
from publish_fce_staged_pages import run_with_io_retry
from publish_staged_pages import PAPER_PREFIX, StagedPublisher, sha256_bytes

SCHEMA = "archive-staged-ket-page-release/v1"
LEVEL = "ket"


def utc_stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def load_specs(manifest: dict) -> list[dict]:
    if manifest.get("schema") != SCHEMA or manifest.get("level") != LEVEL:
        raise ValueError("unsupported KET manifest schema/level")
    if isinstance(manifest.get("sets"), list):
        return manifest["sets"]
    if isinstance(manifest.get("set"), dict):
        return [manifest["set"]]
    raise ValueError("manifest must contain set or sets")


def prepare_set(spec: dict, pub: StagedPublisher, staging: Path):
    validate_page_set(spec, LEVEL)
    durations: list[float] = []
    papers = []
    for paper_index, source in enumerate(spec["papers"]):
        paper = {"minutes": source["minutes"], "audio": [], "script": [], "sections": []}
        for section in source["sections"]:
            pages = [
                run_with_io_retry(
                    lambda name=name: pub.staged_image(staging, name),
                    f"{spec['id']} image {name[:12]}",
                )
                for name in section["pages"]
            ]
            output_section = {
                "pages": pages,
                "mode": section["mode"],
                "keys": list(section["keys"]),
            }
            if "passage" in section:
                output_section["passage"] = section["passage"]
            if "questions" in section:
                output_section["questions"] = section["questions"]
            paper["sections"].append(output_section)

        if paper_index == 1:
            audio_names = []
            for name in source["audio"]:
                sha = name[:-4] if name.endswith(".mp3") else name
                uploaded, duration = run_with_io_retry(
                    lambda sha=sha: pub.audio(sha), f"{spec['id']} audio {sha[:12]}"
                )
                audio_names.append(uploaded)
                durations.append(duration)
            paper["audio"] = list(dict.fromkeys(audio_names))
            if len(paper["audio"]) != 5:
                raise ValueError(f"{spec['id']}: expected five unique listening tracks")
            paper["minutes"] = max(30, int(sum(durations) // 60) + 1)
            paper["script"] = [
                run_with_io_retry(
                    lambda name=name: pub.staged_image(staging, name),
                    f"{spec['id']} script {name[:12]}",
                )
                for name in source.get("script", [])
            ]
        elif source.get("audio") or source.get("script"):
            raise ValueError(f"{spec['id']}: only listening may contain audio/script")
        papers.append(paper)

    result = {"id": spec["id"], "name": spec["name"], "papers": papers}
    validate_page_set(result, LEVEL)
    return result, durations


def verification_summary(manifest_path: Path, spec: dict, manifest: dict) -> dict:
    evidence = manifest.get("evidence", {})
    result = {
        "source_pdf_sha256": evidence.get("source_pdf_sha256"),
        "answer_visual_file": evidence.get("answer_visual_file"),
        "answer_pages": evidence.get("answer_pages"),
        "source_page_indices": evidence.get("source_page_indices"),
        "quality_boundary": evidence.get("quality_boundary"),
        "accepted_structured_questions": evidence.get("accepted_structured_questions", 0),
    }
    vf_name = spec.get("verification_file") or manifest.get("verification_file")
    if vf_name:
        path = manifest_path.parent / str(vf_name)
        if path.is_file():
            data = json.loads(path.read_text(encoding="utf-8"))
            for key in (
                "answer_visual_check", "question_page_map_check", "speaking_visual_check",
                "audio_mapping_check", "listening_script_pages", "quality_boundary",
                "accepted_structured_questions",
            ):
                if key in data:
                    result[key] = data[key]
    return {k: v for k, v in result.items() if v is not None}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--staging-dir", required=True)
    ap.add_argument("--library", default="/var/tmp/ae-samples-y7sjkw5i/library-v1/library.sqlite")
    ap.add_argument("--work-dir", default="/var/tmp/ae-samples-y7sjkw5i/library-v1/ket_release")
    ap.add_argument("--expected-prefix-ids", default=",".join(expected_prefix_for(LEVEL)))
    ap.add_argument("--expected-new-id", default=None)
    ap.add_argument("--publish", action="store_true")
    args = ap.parse_args()

    started = time.monotonic()
    manifest_path = Path(args.manifest).resolve()
    staging = Path(args.staging_dir).resolve()
    work = Path(args.work_dir)
    run_dir = work / ("run-" + utc_stamp())
    backup_dir = work / "backups"
    run_dir.mkdir(parents=True, exist_ok=True)
    backup_dir.mkdir(parents=True, exist_ok=True)

    with (work / "ket_publish.lock").open("a+") as lock_file:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        specs = load_specs(manifest)
        if args.expected_new_id and (len(specs) != 1 or specs[0].get("id") != args.expected_new_id):
            raise ValueError("--expected-new-id requires exactly that manifest set")

        pub = StagedPublisher(Path(args.library), work / "audio-cache", args.publish)
        built = []
        durations_by_id: dict[str, list[float]] = {}
        for spec in specs:
            started_set = time.monotonic()
            public_set, durations = prepare_set(spec, pub, staging)
            durations_by_id[public_set["id"]] = [round(x, 3) for x in durations]
            built.append((spec, public_set, time.monotonic() - started_set))

        index_rel = PAPER_PREFIX + f"{LEVEL}.json"
        current = run_with_io_retry(lambda: pub.storage.get_bytes(index_rel), "read current ket index")
        before_sha = sha256_bytes(current)
        (run_dir / f"{LEVEL}.before.json").write_bytes(current)
        index = json.loads(current)
        if index.get("level") != LEVEL or index.get("schema") != 1 or not isinstance(index.get("sets"), list):
            raise ValueError("current ket index shape invalid")

        expected_prefix = [x.strip() for x in args.expected_prefix_ids.split(",") if x.strip()]
        existing_ids = [s.get("id") for s in index["sets"]]
        if existing_ids[: len(expected_prefix)] != expected_prefix:
            raise ValueError(f"unexpected ket index prefix: {existing_ids}")
        if len(existing_ids) != len(set(existing_ids)):
            raise ValueError("duplicate existing ket ids")

        by_id = {s["id"]: s for s in index["sets"]}
        evidence_rows = []
        timings = {}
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
                "audio_duration_sec": durations_by_id[sid],
                "elapsed_sec": round(elapsed, 3),
                "verification": verification_summary(manifest_path, spec, manifest),
            })

        result_ids = [s["id"] for s in index["sets"]]
        if len(result_ids) != len(set(result_ids)):
            raise ValueError("duplicate result ket ids")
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
            latest = run_with_io_retry(lambda: pub.storage.get_bytes(index_rel), "CAS latest ket index")
            if sha256_bytes(latest) != before_sha:
                (run_dir / f"{LEVEL}.concurrent.json").write_bytes(latest)
                raise RuntimeError("ket index changed between build and commit; CAS aborted")
            backup = backup_dir / f"{LEVEL}-{before_sha[:12]}-{utc_stamp()}.json"
            backup.write_bytes(current)
            report["backup_index"] = backup.name
            bucket = pub.storage._bucket()
            key = pub.storage.object_key_for_relative(index_rel)
            run_with_io_retry(
                lambda: bucket.put_object(key, body, headers={
                    "Content-Type": "application/json", "Cache-Control": "no-cache"}),
                "commit ket index",
            )
            readback = run_with_io_retry(lambda: pub.storage.get_bytes(index_rel), "read back ket index")
            if readback != body:
                raise RuntimeError("final ket index readback mismatch")
            report["after_index_sha256"] = sha256_bytes(readback)
            report["index_status"] = "published"

        report_path = run_dir / "release_report.json"
        report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        (work / "latest-report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        print(json.dumps(report, ensure_ascii=False, indent=2))
        print("REPORT", report_path)
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
