"""Prepare once per vetted panel. The live API only reads completed lessons."""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
import logging
from pathlib import Path
import tempfile
import time
from typing import Any, Callable

from app.services import tapbook_lesson as lesson, tapbook_vision as vision

BANDS = ("starter", "builder", "explorer")
log = logging.getLogger(__name__)


def _hash(value: Any) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def _path(row: dict) -> Path:
    # A corrected caption or a change of side must not reuse the old answer.
    digest = _hash([vision._VERSION, lesson.VERSION, row])
    return vision._cache_root() / "lessons" / str(lesson.VERSION) / digest[:2] / f"{digest}.json"


def _read(path: Path) -> dict | None:
    try:
        if path.is_symlink() or path.stat().st_size > 12288:
            return None
        record = json.loads(path.read_bytes())
        if not isinstance(record, dict):
            return None
        plans = record.get("plans")
        if not isinstance(plans, dict) or record.get("checksum") != _hash([path.stem, plans]):
            return None
        if any(band not in BANDS or not isinstance(plan, dict) or plan.get("band") != band
               for band, plan in plans.items()):
            return None
        return plans
    except (OSError, ValueError, RecursionError):
        return None


def prepare(row: dict) -> str:
    """Only the batch writes. An empty, versioned record means no reliable exercise."""
    path = _path(row)
    previous = _read(path)
    if previous is not None:
        return "reused" if previous else "unsupported"
    plans = {}
    for band in BANDS:
        plan = lesson.compile_lesson(row, band)
        if plan:
            plans[band] = plan
    record = {"plans": plans, "checksum": _hash([path.stem, plans])}
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    temp = Path(tmp.name)
    try:
        with tmp:
            tmp.write(json.dumps(record).encode())
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)
    return "created" if plans else "unsupported"


def prepare_rows(rows: list[dict], counts: Counter | None = None) -> None:
    for row in rows:
        try:
            state = prepare(row)
        except (OSError, ValueError, KeyError, TypeError, IndexError) as exc:
            # A lesson issue cannot discard a valid observation or stop the GPU batch.
            log.warning("Could not prepare illustration lesson (%s)", type(exc).__name__)
            state = "failed"
        if counts is not None:
            counts[state] += 1


def attach(rows: list[dict]) -> list[dict]:
    """Do not synthesize, send an image, or write to disk during a lesson."""
    result = []
    for row in rows:
        plans = _read(_path(row))
        result.append({**row, "lessons": plans} if plans else row)
    return result


def cached_page(directory: Path, image: Any) -> list[dict]:
    try:
        raw = vision._read_image(directory, image)
        if raw:
            return attach(vision.cached_illustrations(raw))
    except (OSError, ValueError, RuntimeError):
        pass
    return []


def backfill(*, pressure: Callable[[], str] | None = None) -> Counter:
    """Compile only existing, validated text. No raw books, inference, or student data."""
    root = vision._cache_root()
    counts = Counter()
    for folder, reader in ((root / "offline" / vision._VERSION, vision._read_offline),
                           (root, vision._read_cache)):
        for path in folder.glob("*.json"):
            if path.is_symlink() or len(path.stem) != 64:
                continue
            if pressure and counts["checked"] % 48 == 0 and pressure():
                counts["busy"] += 1
                return counts
            if (root / "lessons.pause").exists():
                counts["paused"] += 1
                return counts
            rows = reader(path)
            if rows:
                prepare_rows(rows, counts)
            counts["checked"] += 1
            if counts["checked"] % 12 == 0:
                time.sleep(.08)
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backfill", required=True, action="store_true",
                        help="Prepare lessons for previously cached illustrations")
    parser.parse_args()
    from scripts.guard_tapbook_batch import pressure

    stats = backfill(pressure=lambda: pressure(starting=False))
    print(json.dumps(stats), flush=True)
    if stats["busy"]:
        raise SystemExit(75)
    if stats["failed"]:
        raise SystemExit(1)
