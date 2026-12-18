"""Incremental, read-back verified OSS publisher for Cambridge paper indexes.

The publisher reuses ``tools.cambridge.papers.build`` for rendering pages and
audio, stages every media object by content hash, uploads only missing objects,
reads back every referenced object to compare bytes, validates the resulting
index against the 47-type catalog, and writes the level index last.

Existing indexes (for example the already-live FCE index) are never overwritten
when their content differs: they are reported as blocked/preserved instead.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

from . import validate

PREFIX = "exam/cambridge/papers/v1/"
LEVEL_COUNTS = {"fce": 4, "ket": 6, "pet": 7}
LEVEL_SETS = {
    "ket": ["ket", "ket2", "ket3", "ket4", "ket5", "ket6"],
    "pet": ["pet", "pet2", "pet3", "pet4", "pet5", "pet6", "pet7"],
    "fce": ["fce", "fce2", "fce3", "fce4"],
}


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _default_storage():
    from app.services import oss_storage
    if not oss_storage.oss_configured():
        raise RuntimeError("OSS is not configured in this runtime")
    return oss_storage


def sync_asset(storage, prefix: str, filename: str, data: bytes,
               cache: set[str]) -> dict:
    """Ensure a hash-named media object exists and matches its local bytes."""
    path = prefix + filename
    expected = filename.split(".")[0]
    if _sha(data) != expected:
        raise ValueError(f"asset name is not its sha256: {filename}")
    existed = storage.object_exists(path)
    if not existed:
        storage.put_bytes(path, data)
    got = storage.get_bytes(path)
    if got != data or _sha(got) != expected:
        raise ValueError(f"OSS read-back mismatch for {path}")
    cache.add(path)
    return {
        "path": path, "filename": filename, "size": len(data),
        "status": "existing" if existed else "uploaded",
        "readback_ok": True,
    }


def write_index(storage, prefix: str, level: str, body: bytes,
                preserve_existing: set[str]) -> dict:
    """Write the level index last after verifying any existing version."""
    path = prefix + level + ".json"
    digest = _sha(body)
    existed = storage.object_exists(path)
    if existed:
        current = storage.get_bytes(path)
        if current == body:
            return {"path": path, "status": "unchanged", "sha256": digest,
                    "readback_ok": True}
        if level in preserve_existing:
            return {
                "path": path, "status": "blocked_existing_diff",
                "sha256": digest,
                "existing_sha256": _sha(current),
                "readback_ok": True,
            }
    bucket = storage._bucket()
    key = storage.object_key_for_relative(path)
    bucket.put_object(
        key, body,
        headers={"Content-Type": "application/json",
                 "Cache-Control": "no-cache"})
    got = storage.get_bytes(path)
    if got != body:
        raise ValueError(f"index read-back mismatch for {path}")
    return {"path": path, "status": "written", "sha256": digest,
            "readback_ok": True}


def publish_level(level: str, samples_dir: Path, storage, *, work_dir: Path,
                  prefix: str = PREFIX,
                  preserve_existing: set[str] | None = None,
                  build_fn=None, save_assets: bool = True) -> dict:
    if level not in LEVEL_COUNTS:
        raise ValueError(f"unknown level {level}")
    if preserve_existing is None:
        preserve_existing = {"fce"}
    if build_fn is None:
        from tools.cambridge import papers as build_mod
        build_fn = build_mod.build
    staging = work_dir / "staged" / level
    staging.mkdir(parents=True, exist_ok=True)

    def save(data: bytes, ext: str) -> str:
        filename = f"{_sha(data)}.{ext}"
        target = staging / filename
        if not target.exists():
            target.write_bytes(data)
        return filename

    sets = []
    for code in LEVEL_SETS[level]:
        sets.append(build_fn(samples_dir, code, save))
    index = {"level": level, "schema": 1, "sets": sets}
    body = json.dumps(index, ensure_ascii=False).encode("utf-8")

    validation = validate.validate_index(
        level, index, mode="published", expect_sets=LEVEL_COUNTS[level])
    if not validation.passed:
        problems = [i.line() for i in validation.errors[:10]]
        raise ValueError("index validation failed: " + "; ".join(problems))

    filenames: list[str] = []
    for item in sets:
        for paper in item["papers"]:
            filenames.extend(paper.get("script", []))
            filenames.extend(paper.get("audio", []))
            for section in paper.get("sections", []):
                filenames.extend(section.get("pages", []))
    unique = sorted(set(filenames))
    cache: set[str] = set()
    assets = []
    for filename in unique:
        staged = staging / filename
        if not staged.exists():
            raise ValueError(f"referenced asset not staged: {filename}")
        data = staged.read_bytes()
        assets.append(sync_asset(storage, prefix, filename, data, cache))
    index_result = write_index(storage, prefix, level, body, preserve_existing)

    if not save_assets:
        for staged in staging.iterdir():
            staged.unlink()
        try:
            staging.rmdir()
        except OSError:
            pass
    else:
        # keep only a manifest to allow resume/audit
        (staging / "_manifest.json").write_text(json.dumps({
            "level": level, "assets": unique,
            "index_sha256": _sha(body)}, ensure_ascii=False, indent=2),
            encoding="utf-8")
    return {
        "level": level,
        "sets": LEVEL_SETS[level],
        "sets_count": len(sets),
        "assets_total": len(unique),
        "assets_uploaded": sum(1 for a in assets if a["status"] == "uploaded"),
        "assets_existing_verified": sum(
            1 for a in assets if a["status"] == "existing"),
        "assets_readback_ok": sum(1 for a in assets if a["readback_ok"]),
        "asset_bytes": sum(a["size"] for a in assets),
        "index": index_result,
        "validation": {
            "passed": validation.passed,
            "sets": len(validation.sets),
            "parts_ok": validation.parts_ok,
            "parts_total": validation.parts_total,
            "objective_questions": validation.objective_questions,
            "errors": [i.line() for i in validation.errors],
        },
    }


def publish_all(samples_dir: Path | str, *, storage=None, work_dir: Path | str,
                levels: list[str] | None = None,
                prefix: str = PREFIX,
                preserve_existing: set[str] | None = None,
                build_fn=None) -> dict:
    samples_dir = Path(samples_dir)
    work_dir = Path(work_dir)
    work_dir.mkdir(parents=True, exist_ok=True)
    storage = storage or _default_storage()
    levels = levels or ["ket", "pet", "fce"]
    results = []
    for level in levels:
        res = publish_level(
            level, samples_dir, storage, work_dir=work_dir, prefix=prefix,
            preserve_existing=preserve_existing, build_fn=build_fn)
        results.append(res)
        print("published/verified", level,
              "assets", res["assets_total"],
              "uploaded", res["assets_uploaded"],
              "index", res["index"]["status"], flush=True)
    report = {"prefix": prefix, "levels": results}
    (work_dir / "publish_report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--samples", type=Path, required=True)
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--levels", nargs="+", default=["ket", "pet", "fce"],
                        choices=["ket", "pet", "fce"])
    parser.add_argument("--preserve-existing", nargs="*", default=["fce"])
    args = parser.parse_args(argv)
    report = publish_all(
        args.samples, work_dir=args.work_dir, levels=args.levels,
        preserve_existing=set(args.preserve_existing))
    print(json.dumps({
        "levels": [{
            "level": r["level"], "assets_total": r["assets_total"],
            "uploaded": r["assets_uploaded"],
            "existing_verified": r["assets_existing_verified"],
            "readback_ok": r["assets_readback_ok"],
            "index": r["index"]["status"],
            "validation_passed": r["validation"]["passed"],
        } for r in report["levels"]]
    }, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())