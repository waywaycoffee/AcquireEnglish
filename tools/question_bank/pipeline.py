"""Material pipeline counts for the Cambridge question bank.

The handoff report must break down how many source files were discovered,
parsed, deduplicated, missing, ingested, published and accessible. This module
keeps one entry per source file (the inventory path is the dedup key); an
entry's stage advances as the file moves through the pipeline. It stores no
question content - only provenance, stage and a short note.

Stages follow the handoff order:

* ``discovered``  盘点快照中发现的文件
* ``parsed``      已提取文本 / 已 OCR
* ``deduped``     已按路径与内容摘要去重
* ``missing``     缺材料或低置信度，进入复核队列
* ``ingested``    已写入结构化题库记录
* ``published``   已上传 OSS 索引 / 对象
* ``accessible``  逐对象回读，App 可访问

The ledger lives under ``.tmp/`` (gitignored); counts default to zero until a
pipeline run records entries.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from datetime import date
from pathlib import Path

from . import spec

DISCOVERED = "discovered"
PARSED = "parsed"
DEDUPED = "deduped"
MISSING = "missing"
INGESTED = "ingested"
PUBLISHED = "published"
ACCESSIBLE = "accessible"

STAGES = (DISCOVERED, PARSED, DEDUPED, MISSING, INGESTED,
          PUBLISHED, ACCESSIBLE)

REQUIRED = ("inventory_path", "stage", "level")


class PipelineError(ValueError):
    pass


def _is_sha256(value: str) -> bool:
    return (isinstance(value, str) and len(value) == 64
            and all(c in "0123456789abcdef" for c in value))


def validate_entry(entry: dict) -> list[str]:
    """Return problems that keep this ledger entry out of the pipeline report."""
    problems: list[str] = []
    if not isinstance(entry, dict):
        return ["entry is not an object"]
    for key in REQUIRED:
        if key not in entry:
            problems.append(f"missing {key}")
    if problems:
        return problems
    path = entry.get("inventory_path")
    if not isinstance(path, str) or not path.strip():
        problems.append("inventory_path is empty")
    stage = entry.get("stage")
    if stage not in STAGES:
        problems.append(f"stage {stage!r} must be one of {STAGES}")
    level = entry.get("level")
    if level and level not in spec.LEVELS:
        problems.append(f"level {level!r} must be one of {list(spec.LEVELS)}")
    digest = entry.get("sha256") or ""
    if digest and not _is_sha256(digest):
        problems.append("sha256 must be 64 lowercase hex chars")
    if not isinstance(entry.get("note", ""), str):
        problems.append("note must be a string")
    return problems


def normalize(entry: dict) -> dict:
    """Validate and fill default fields for one ledger entry."""
    problems = validate_entry(entry)
    if problems:
        raise PipelineError("; ".join(problems))
    return {
        "inventory_path": entry["inventory_path"].strip(),
        "sha256": entry.get("sha256") or "",
        "level": entry["level"] or "",
        "stage": entry["stage"],
        "note": entry.get("note", ""),
        "updated_at": entry.get("updated_at") or date.today().isoformat(),
    }


def load(path: Path) -> list[dict]:
    path = Path(path)
    if not path.exists():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise PipelineError(f"{path.name}: {exc}") from None
    if not isinstance(data, list):
        raise PipelineError(f"{path.name}: ledger must be a list")
    entries = []
    seen: set[str] = set()
    for raw in data:
        entry = normalize(raw)
        if entry["inventory_path"] in seen:
            raise PipelineError(f"duplicate entry {entry['inventory_path']}")
        seen.add(entry["inventory_path"])
        entries.append(entry)
    return entries


def save(path: Path, entries: list[dict]) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(entries, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8")


def upsert(entries: list[dict], entry: dict) -> list[dict]:
    """Add or replace an entry by inventory_path; returns the new list."""
    normalized = normalize(entry)
    result = [e for e in entries if e["inventory_path"] != normalized["inventory_path"]]
    result.append(normalized)
    return result


def summarize(entries: list[dict]) -> dict[str, dict[str, int]]:
    """Count entries per stage, overall and split by level.

    Returns ``{"total": {stage: count}, "by_level": {level: {stage: count}}}``.
    Every stage appears with a zero default so the report has stable rows.
    """
    total = {stage: 0 for stage in STAGES}
    by_level: dict[str, dict[str, int]] = {}
    for entry in entries:
        total[entry["stage"]] += 1
        level = entry["level"] or "other"
        block = by_level.setdefault(level, {stage: 0 for stage in STAGES})
        block[entry["stage"]] += 1
    return {"total": total, "by_level": by_level}
