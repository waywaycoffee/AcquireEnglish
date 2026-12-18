"""Per-part proofreading records for the Cambridge question bank.

A record is the evidence that one Part was checked against the original PDF and
answer table. Release is gated on records, never on the structural validator:
the validator can prove a set is well formed, only a record says the keys match
the paper.

One JSON file per Part, named ``<code>.<paper>.<part>.json``.
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass
from datetime import date
from pathlib import Path

from . import spec

STATUSES = ("pending", "passed", "rejected")
REQUIRED = ("schema", "level", "code", "paper", "part", "source", "items",
            "proofread")
SOURCE_FIELDS = ("inventory_path", "sha256")


class RecordError(ValueError):
    pass


def filename(code: str, paper: int, part: int) -> str:
    return f"{code}.{paper}.{part}.json"


def skeleton(level_id: str, code: str, paper_index: int,
             part_index: int) -> dict:
    """An unproven record: shape is right, nothing has been checked yet."""
    level_spec = spec.level(level_id)
    part = level_spec.papers[paper_index - 1].parts[part_index - 1]
    count = part.questions or 1
    items = []
    for number in range(1, count + 1):
        items.append({
            "number": number,
            "page": 0,
            "region": [0, 0, 0, 0],
            "stem": "",
            "options": [],
            "accepted": [],
            "audio": None,
            "subjective": None,
            "proofread": {"result": "pending", "by": "", "at": "",
                          "note": ""},
        })
    return {
        "schema": 1,
        "level": level_id,
        "code": code,
        "paper": paper_index,
        "part": part_index,
        "source": {
            "inventory_path": "",
            "sha256": "",
            "answer_key_path": "",
            "pages": [],
        },
        "shared_material": [],
        "items": items,
        "proofread": {"status": "pending", "by": "", "at": "", "note": ""},
        "notes": "",
    }


def _is_int(value) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def _check_region(region) -> list[str]:
    if not isinstance(region, list) or len(region) != 4:
        return ["region must be [x0, y0, x1, y1]"]
    if not all(isinstance(v, (int, float)) and not isinstance(v, bool)
               for v in region):
        return ["region values must be numbers"]
    x0, y0, x1, y1 = region
    problems = []
    if x0 < 0 or y0 < 0:
        problems.append("region starts before the page origin")
    if x1 <= x0 or y1 <= y0:
        problems.append("region is empty")
    return problems


def _check_audio(audio) -> list[str]:
    if not isinstance(audio, dict):
        return ["audio must be an object"]
    problems = []
    if not isinstance(audio.get("file"), str) or not audio["file"].strip():
        problems.append("audio.file is empty")
    start, end = audio.get("start"), audio.get("end")
    if not isinstance(start, (int, float)) or isinstance(start, bool):
        problems.append("audio.start is not a number")
    if not isinstance(end, (int, float)) or isinstance(end, bool):
        problems.append("audio.end is not a number")
    if isinstance(start, (int, float)) and isinstance(end, (int, float)):
        if start < 0:
            problems.append("audio.start is negative")
        if end <= start:
            problems.append("audio.end is not after audio.start")
    return problems


def _check_shared_track(track, items):
    """Validate an explicitly shared listening passage without inventing question cuts."""
    problems = _check_audio(track)
    if problems:
        return problems
    for field in ("sha256", "transcript_sha256"):
        value = track.get(field)
        if not isinstance(value, str) or len(value) != 64 or any(
                ch not in "0123456789abcdef" for ch in value):
            problems.append(f"invalid shared audio {field}")
    duration = track.get("duration_sec")
    if not all(isinstance(v, (int, float)) and not isinstance(v, bool)
               and math.isfinite(v) for v in (duration, track["start"], track["end"])) or track["end"] > duration:
        problems.append("shared audio outside track")
    for item in items:
        refs = item.get("audio_refs") if isinstance(item, dict) else None
        if not isinstance(refs, list) or len(refs) != 1 or not isinstance(refs[0], dict) or (
                refs[0].get("filename"), refs[0].get("sha256"), refs[0].get("duration_sec")) != (
                track["file"], track["sha256"], duration):
            problems.append("shared audio does not match question media")
            break
    return problems


def _check_subjective(part: spec.PartSpec, subjective) -> list[str]:
    if not isinstance(subjective, dict):
        return ["subjective requirement is missing"]
    problems = []
    minimum = subjective.get("min_words")
    maximum = subjective.get("max_words")
    target = subjective.get("target_words")
    if target is not None and (not _is_int(target) or target <= 0):
        problems.append("subjective.target_words must be a positive int")
    # A spoken interview has a duration, not a word minimum. B1 writing
    # specifies an approximate length, not a hard lower bound.
    if minimum is None and (part.focus == spec.SPEAKING or target is not None):
        if maximum is not None:
            problems.append("subjective.max_words needs a minimum")
    elif not _is_int(minimum) or minimum <= 0:
        problems.append("subjective.min_words must be a positive int")
    if maximum is not None and _is_int(minimum) and (not _is_int(maximum) or maximum < minimum):
        problems.append("subjective.max_words must be >= min_words")
    requirement = subjective.get("requirement")
    if not isinstance(requirement, str) or not requirement.strip():
        problems.append("subjective.requirement is empty")
    if part.focus == spec.SPEAKING:
        if not _is_int(subjective.get("seconds")) or \
                subjective["seconds"] <= 0:
            problems.append("subjective.seconds must be a positive int")
    return problems


def validate_record(record: dict, level_id: str | None = None,
                    *, strict: bool | None = None) -> list[str]:
    """Problems that keep this Part out of the release gate.

    A ``pending`` record only has to be well shaped: evidence fields may stay
    empty until someone proofreads the Part. A ``passed`` record is checked in
    full - page anchors, answer variants, audio ranges, word limits - and every
    item must carry its own passing result.
    """
    problems: list[str] = []
    if not isinstance(record, dict):
        return ["record is not an object"]
    for key in REQUIRED:
        if key not in record:
            problems.append(f"missing {key}")
    if problems:
        return problems
    if record["schema"] != 1:
        problems.append("schema must be 1")
    level_id = level_id or record.get("level")
    if record.get("level") != level_id:
        problems.append(f"level {record.get('level')!r} != {level_id!r}")
        return problems
    level_spec = spec.level(level_id)
    code = record.get("code")
    if code not in level_spec.codes():
        problems.append(f"code {code!r} is not a published set of {level_id}")
    paper_index, part_index = record.get("paper"), record.get("part")
    if not _is_int(paper_index) or not 1 <= paper_index <= len(level_spec.papers):
        problems.append(f"paper {paper_index!r} out of range")
        return problems
    paper_spec = level_spec.papers[paper_index - 1]
    if not _is_int(part_index) or not 1 <= part_index <= len(paper_spec.parts):
        problems.append(f"part {part_index!r} out of range")
        return problems
    part = paper_spec.parts[part_index - 1]

    proof = record.get("proofread")
    status = proof.get("status") if isinstance(proof, dict) else None
    if strict is None:
        strict = status == "passed"

    source = record.get("source")
    if not isinstance(source, dict):
        problems.append("source must be an object")
    else:
        for field in SOURCE_FIELDS:
            value = source.get(field)
            if not isinstance(value, str):
                problems.append(f"source.{field} must be a string")
            elif strict and not value.strip():
                problems.append(f"source.{field} is empty")
        digest = source.get("sha256", "")
        if digest and (not isinstance(digest, str) or len(digest) != 64 or
                       any(c not in "0123456789abcdef" for c in digest)):
            problems.append("source.sha256 must be 64 lowercase hex chars")

    shared = record.get("shared_material", [])
    if not isinstance(shared, list) or any(
            not isinstance(s, str) or not s.strip() for s in shared):
        problems.append("shared_material must be a list of ids")

    items = record.get("items")
    expected = part.questions or 1
    if not isinstance(items, list):
        problems.append("items must be a list")
        items = []
    elif len(items) != expected:
        problems.append(f"{len(items)} items, expected {expected}")

    end_by_file = {}
    shared_track = record.get("shared_audio")
    if shared_track is not None:
        if part.focus != spec.LISTENING:
            problems.append("shared audio outside listening")
        else:
            problems.extend(_check_shared_track(shared_track, items))
    seen_numbers: set[int] = set()
    for position, item in enumerate(items, start=1):
        spot = f"q{position}"
        if not isinstance(item, dict):
            problems.append(f"{spot}: item is not an object")
            continue
        number = item.get("number")
        if not _is_int(number) or number != position:
            problems.append(f"{spot}: number {number!r} is not {position}")
        elif number in seen_numbers:
            problems.append(f"{spot}: duplicate number {number}")
        else:
            seen_numbers.add(number)
        page = item.get("page")
        options = item.get("options", [])
        if not isinstance(options, list):
            problems.append(f"{spot}: options must be a list")
            options = []
        accepted = item.get("accepted")
        if accepted is None:
            accepted = []
        if not isinstance(accepted, list):
            problems.append(f"{spot}: accepted must be a list")
            accepted = []
        if not strict:
            item_proof = item.get("proofread")
            if not isinstance(item_proof, dict) or \
                    item_proof.get("result") not in STATUSES:
                problems.append(
                    f"{spot}: proofread.result must be one of {STATUSES}")
            continue
        if not _is_int(page) or page < 1:
            problems.append(f"{spot}: page must be a page number >= 1")
        for problem in _check_region(item.get("region")):
            problems.append(f"{spot}: {problem}")
        if not isinstance(item.get("stem", ""), str):
            problems.append(f"{spot}: stem must be a string")
        if part.is_choice:
            letters = [str(o).strip() for o in options]
            if len(options) not in part.choice_set:
                allowed = " or ".join(str(n) for n in part.choice_set)
                problems.append(
                    f"{spot}: {len(options)} options, expected {allowed}")
            elif letters != list("ABCDEFGH"[:len(options)]):
                problems.append(f"{spot}: options {letters} are not A, B, C…")
        elif options:
            problems.append(f"{spot}: options on a part without printed choices")
        if not accepted and part.mode >= 0:
            problems.append(f"{spot}: accepted answers are empty")
        variants = [str(a).strip() for a in accepted]
        if any(not v for v in variants):
            problems.append(f"{spot}: empty accepted variant")
        if part.is_choice and variants:
            allowed = "ABCDEFGH"[:max(len(options), part.choices)]
            for variant in variants:
                if len(variant) != 1 or variant not in allowed:
                    problems.append(
                        f"{spot}: accepted {variant!r} is not one of {allowed}")
            if options:
                labels = {str(o).strip() for o in options}
                if not set(variants) <= labels:
                    problems.append(
                        f"{spot}: accepted answers outside the printed options")
        audio = item.get("audio")
        if part.focus == spec.LISTENING and shared_track is not None:
            if audio is not None:
                problems.append(f"{spot}: both shared and individual audio")
        elif part.focus == spec.LISTENING:
            for problem in _check_audio(audio):
                problems.append(f"{spot}: {problem}")
            if isinstance(audio, dict) and not _check_audio(audio):
                start = audio["start"]
                previous_end = end_by_file.get(audio["file"])
                if previous_end is not None and start + 0.001 < previous_end:
                    problems.append(f"{spot}: audio starts before the previous "
                                    "item ends")
                end_by_file[audio["file"]] = audio["end"]
        elif audio is not None:
            problems.append(f"{spot}: audio on a non-listening part")
        subjective = item.get("subjective")
        if part.focus in (spec.WRITING, spec.SPEAKING):
            for problem in _check_subjective(part, subjective):
                problems.append(f"{spot}: {problem}")
        elif subjective is not None:
            problems.append(f"{spot}: subjective requirement on an objective part")
        item_proof = item.get("proofread")
        if not isinstance(item_proof, dict) or \
                item_proof.get("result") not in STATUSES:
            problems.append(f"{spot}: proofread.result must be one of {STATUSES}")

    if not isinstance(proof, dict):
        problems.append("proofread must be an object")
    else:
        if status not in STATUSES:
            problems.append(f"proofread.status must be one of {STATUSES}")
        if status == "passed":
            for field in ("by", "at"):
                if not isinstance(proof.get(field), str) or \
                        not proof.get(field, "").strip():
                    problems.append(f"proofread.{field} is required when passed")
            unproven = [
                f"q{i}" for i, item in enumerate(items, start=1)
                if not isinstance(item, dict)
                or (item.get("proofread") or {}).get("result") != "passed"
            ]
            if unproven:
                problems.append("items not passed: " + ", ".join(unproven))
    if shared and isinstance(items, list):
        used = {item.get("shared_material") for item in items
                if isinstance(item, dict) and item.get("shared_material")}
        unknown = used - set(shared)
        if unknown:
            problems.append(f"items reference unknown shared material {sorted(unknown)}")
    return problems


@dataclass
class Coverage:
    level: str
    parts: int  # Part types in this level (14 / 16 / 17)
    records_total: int  # sets x parts
    records: int  # files found
    passed: int
    rejected: int
    pending: int
    invalid: list[str]
    types_passed: int

    @property
    def complete(self) -> bool:
        return (self.types_passed == self.parts
                and self.passed == self.records_total
                and not self.invalid)


def load_records(folder: Path) -> dict[tuple[str, int, int], dict]:
    records: dict[tuple[str, int, int], dict] = {}
    folder = Path(folder)
    if not folder.exists():
        return records
    for path in sorted(folder.glob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise RecordError(f"{path.name}: {exc}") from None
        key = (data.get("code"), data.get("paper"), data.get("part"))
        if key in records:
            raise RecordError(f"{path.name}: duplicate record {key}")
        records[key] = data
    return records


def coverage(level_id: str, records: dict[tuple[str, int, int], dict]) -> Coverage:
    level_spec = spec.level(level_id)
    codes = level_spec.codes()
    found = {key: value for key, value in records.items() if key[0] in codes}
    passed = rejected = pending = 0
    invalid: list[str] = []
    types_passed = 0
    for paper in level_spec.papers:
        for part in paper.parts:
            type_ok = True
            for code in codes:
                key = (code, paper.index, part.index)
                record = found.get(key)
                if record is None:
                    pending += 1
                    type_ok = False
                    continue
                problems = validate_record(record, level_id)
                if problems:
                    invalid.append(f"{code}.{paper.index}.{part.index}: "
                                   + "; ".join(problems))
                    type_ok = False
                    continue
                status = record["proofread"]["status"]
                if status == "passed":
                    passed += 1
                else:
                    if status == "rejected":
                        rejected += 1
                    else:
                        pending += 1
                    type_ok = False
            if type_ok:
                types_passed += 1
    return Coverage(
        level=level_id,
        parts=level_spec.part_count,
        records_total=level_spec.part_count * level_spec.set_count,
        records=len(found),
        passed=passed,
        rejected=rejected,
        pending=pending,
        invalid=invalid,
        types_passed=types_passed,
    )


def write_skeletons(folder: Path, level_id: str, codes: list[str] | None = None) -> int:
    level_spec = spec.level(level_id)
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    written = 0
    for code in codes or level_spec.codes():
        for paper in level_spec.papers:
            for part in paper.parts:
                path = folder / filename(code, paper.index, part.index)
                if path.exists():
                    continue
                path.write_text(
                    json.dumps(skeleton(level_id, code, paper.index, part.index),
                               ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8")
                written += 1
    return written


def today() -> str:
    return date.today().isoformat()
