"""Independent acceptance for the 47 Cambridge Part-type standard specimens.

The expected values live in ``fixtures/specimens_47.json``.  They were
transcribed directly from the authorized sample PDFs / answer keys (see
``.tmp/cambridge/gen_specimens.py``) and are frozen, so the parser is graded
against the originals rather than against its own output.

Every specimen reports individual checks:

* ``source_pdf``            role PDF present and sha256 matches the fixture
* ``part_pages``            detected Part page span equals the fixture
* ``cross_page``            multi-page Parts keep all anchors inside the span
* ``question_order``        exam question numbers/order match the paper
* ``question_pages``        every anchor sits on the printed page, bbox valid
* ``options``               printed option width matches the paper (A..N)
* ``answer_key``            key PDF sha256 + parsed answers/variants match
* ``subjective_requirement`` word limit or speaking timing + directive text
* ``audio``                 Part/audio mapping and MP3 durations match
* ``transcript``            authorised audioscript page ends match (blocked
                             when the authorised set has no audioscript)

A specimen passes only when every check is ``passed``.  A missing source or
audioscript is reported as ``blocked`` - never as passed.

Run::

    python -m tools.question_bank.specimens --samples .tmp/cambridge/samples \
        --out .tmp/cambridge/acceptance
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from dataclasses import asdict, dataclass, field
from datetime import datetime
from pathlib import Path

from . import cambridge_parse as cp
from . import spec

FIXTURE = Path(__file__).with_name("fixtures") / "specimens_47.json"
DEFAULT_SAMPLES = (Path(__file__).resolve().parents[2]
                   / ".tmp" / "cambridge" / "samples")

PASSED = "passed"
FAILED = "failed"
BLOCKED = "blocked"


@dataclass
class Check:
    name: str
    status: str
    detail: str = ""


@dataclass
class SpecimenResult:
    id: str
    level: str
    paper: int
    part: int
    skill: str
    checks: list[Check] = field(default_factory=list)
    evidence: dict = field(default_factory=dict)

    @property
    def status(self) -> str:
        if any(c.status == FAILED for c in self.checks):
            return FAILED
        if any(c.status == BLOCKED for c in self.checks) or not self.checks:
            return BLOCKED
        return PASSED

    @property
    def passed(self) -> bool:
        return self.status == PASSED

    def to_dict(self) -> dict:
        data = asdict(self)
        data["status"] = self.status
        return data


def load_fixture(path: Path | str | None = None) -> dict:
    path = Path(path) if path else FIXTURE
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("schema") != 1:
        raise ValueError(f"{path}: schema must be 1")
    parts = data.get("parts")
    if not isinstance(parts, list) or len(parts) != spec.TOTAL_PARTS:
        raise ValueError(f"{path}: expected {spec.TOTAL_PARTS} specimens")
    expected_ids = []
    for level_id, level in spec.LEVELS.items():
        for paper in level.papers:
            for part in paper.parts:
                expected_ids.append(f"{level_id}-{paper.index}-{part.index}")
    got = [p["id"] for p in parts]
    if sorted(got) != sorted(expected_ids):
        raise ValueError(f"{path}: specimen ids do not cover 47 Part types")
    return data


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _norm_text(text: str) -> str:
    return re.sub(r"\s+", " ", text or "").strip().lower()


_MP3_CACHE: dict[Path, float] = {}


def mp3_duration(path: Path) -> float:
    path = Path(path)
    if path not in _MP3_CACHE:
        try:
            from mutagen.mp3 import MP3
        except Exception as exc:  # pragma: no cover - optional dependency
            raise RuntimeError("mutagen is required to measure MP3 durations") from exc
        _MP3_CACHE[path] = round(float(MP3(str(path)).info.length), 3)
    return _MP3_CACHE[path]


def _check(name: str, ok: bool, detail: str = "") -> Check:
    return Check(name, PASSED if ok else FAILED, detail)


def accept_specimen(entry: dict, samples_dir: Path | str, *,
                    caches: dict | None = None) -> SpecimenResult:
    """Verify one Part-type specimen against its fixture entry."""
    samples_dir = Path(samples_dir)
    caches = caches if caches is not None else {}
    result = SpecimenResult(entry["id"], entry["level"], entry["paper"],
                            entry["part"], entry["skill"])
    evidence = result.evidence

    def cached(key, loader):
        if key not in caches:
            caches[key] = loader()
        return caches[key]

    # -- source PDF -----------------------------------------------------
    pdf = samples_dir / entry["role_pdf"]
    if not pdf.exists():
        result.checks.append(Check("source_pdf", BLOCKED,
                                   f"missing authorized sample {entry['role_pdf']}"))
        result.checks.append(Check("part_pages", BLOCKED, "source missing"))
        return result
    digest = _sha256(pdf)
    evidence["pdf_sha256"] = digest[:16]
    ok = digest == entry["pdf_sha256"]
    result.checks.append(_check(
        "source_pdf", ok,
        "sha256 matches fixture" if ok else
        f"sha256 {digest[:16]} != fixture {entry['pdf_sha256'][:16]}"))
    if not ok:
        return result

    try:
        pages = cached(("pdf", entry["role_pdf"]),
                       lambda: cp.load_pdf_pages(pdf))
        parsed = cp.parse_part(
            pages, entry["part"],
            subjective=entry["skill"] in (spec.WRITING, spec.SPEAKING))
    except Exception as exc:
        result.checks.append(Check("part_pages", FAILED, f"parse error: {exc}"))
        return result

    # -- page span / cross-page material --------------------------------
    pages_ok = parsed.pages == entry["pages"]
    result.checks.append(_check(
        "part_pages", pages_ok,
        f"pages {parsed.pages}" if pages_ok else
        f"parsed {parsed.pages} != fixture {entry['pages']}"))
    evidence["pages"] = parsed.pages

    if len(entry["pages"]) > 1:
        ordered = sorted(parsed.locations.values(),
                         key=lambda q: (q.page, q.bbox[1]))
        anchors_inside = all(q.page in parsed.pages for q in ordered)
        monotonic = all(
            (a.page, a.bbox[1]) <= (b.page, b.bbox[1])
            for a, b in zip(ordered, ordered[1:]))
        result.checks.append(_check(
            "cross_page", anchors_inside and monotonic,
            f"shared material pages {parsed.pages}"))
    else:
        result.checks.append(Check("cross_page", PASSED, "single page"))

    # -- question numbers / anchors -------------------------------------
    fixture_numbers = entry.get("question_numbers") or []
    if entry["skill"] in (spec.WRITING, spec.SPEAKING):
        result.checks.append(Check(
            "question_order", PASSED,
            f"subjective task ({entry['skill']})"))
        result.checks.append(Check(
            "question_pages", PASSED, "no numbered objective items"))
    else:
        order_ok = (parsed.question_numbers == fixture_numbers
                    and len(parsed.locations) == len(fixture_numbers))
        result.checks.append(_check(
            "question_order", order_ok,
            f"{len(parsed.locations)}/{len(fixture_numbers)} anchors "
            f"({fixture_numbers[0]}..{fixture_numbers[-1]})"
            if order_ok else
            f"parsed numbers {parsed.question_numbers[:5]}..., "
            f"anchors {len(parsed.locations)}/{len(fixture_numbers)}"))
        evidence["question_numbers"] = parsed.question_numbers
        expected_pages = entry.get("question_pages") or {}
        page_problems = []
        for number in fixture_numbers:
            loc = parsed.locations.get(number)
            if loc is None:
                page_problems.append(f"q{number}: no anchor")
                continue
            want = expected_pages.get(str(number))
            if want is not None and loc.page != want:
                page_problems.append(
                    f"q{number}: page {loc.page} != {want}")
            pg = pages[loc.page - 1]
            x0, y0, x1, y1 = loc.bbox
            if not (0 <= x0 < x1 <= pg.width + 1
                    and 0 <= y0 < y1 <= pg.height + 1):
                page_problems.append(f"q{number}: bbox out of page")
        result.checks.append(_check(
            "question_pages", not page_problems,
            f"{len(fixture_numbers)} anchors on printed pages"
            if not page_problems else "; ".join(page_problems[:4])))

    # -- printed options ------------------------------------------------
    options_ok = parsed.choices == entry["choices"]
    result.checks.append(_check(
        "options", options_ok,
        f"choices={parsed.choices}" if options_ok else
        f"choices {parsed.choices} != fixture {entry['choices']}"))
    evidence["choices"] = parsed.choices

    # -- answers --------------------------------------------------------
    if entry["skill"] in (spec.WRITING, spec.SPEAKING):
        if entry["skill"] == spec.WRITING:
            wl = parsed.word_limit or {}
            want = entry.get("word_limit") or {}
            wl_ok = (wl.get("min") == want.get("min")
                     and wl.get("max") == want.get("max"))
            text_ok = _norm_text(entry.get("requirement", "")) in _norm_text(
                "\n".join(pages[p - 1].text for p in parsed.pages))
            result.checks.append(_check(
                "subjective_requirement", wl_ok and text_ok,
                f"words {want.get('min')}..{want.get('max')} :: "
                f"{entry.get('requirement', '')[:48]}"
                if wl_ok and text_ok else
                f"parsed word_limit {wl}, directive present={text_ok}"))
            evidence["word_limit"] = parsed.word_limit
        else:
            minutes = parsed.heading_minutes or []
            want = entry.get("speaking_minutes") or []
            min_ok = minutes == want
            text_ok = _norm_text(entry.get("requirement", "")) in _norm_text(
                "\n".join(pages[p - 1].text for p in parsed.pages))
            result.checks.append(_check(
                "subjective_requirement", min_ok and text_ok,
                f"minutes {want} :: {entry.get('requirement', '')[:48]}"
                if min_ok and text_ok else
                f"parsed minutes {minutes}, directive present={text_ok}"))
            evidence["speaking_minutes"] = parsed.heading_minutes
    else:
        key_path = samples_dir / entry["key_pdf"]
        if not key_path.exists():
            result.checks.append(Check(
                "answer_key", BLOCKED, f"missing {entry['key_pdf']}"))
        else:
            key_sha = _sha256(key_path)
            if key_sha != entry["key_sha256"]:
                result.checks.append(Check(
                    "answer_key", FAILED,
                    f"key sha256 {key_sha[:16]} != "
                    f"fixture {entry['key_sha256'][:16]}"))
            else:
                section = None
                if entry["level"] == "fce":
                    section = ("reading" if entry["paper"] == 1
                               else "listening")
                keys = cached(
                    ("key", entry["key_pdf"], section),
                    lambda: cp.parse_answer_keys(
                        cp.load_pdf_pages(key_path), section=section))
                parsed_part = keys.get(entry["part"], {})
                mismatches = []
                for number in fixture_numbers:
                    want_raw = (entry.get("answers") or {}).get(str(number), "")
                    got_raw = parsed_part.get(number, "")
                    if not want_raw:
                        mismatches.append(f"q{number}: fixture empty")
                    elif cp.answer_signature(got_raw) != cp.answer_signature(want_raw):
                        mismatches.append(
                            f"q{number}: {got_raw!r} != {want_raw!r}")
                extra = sorted(set(parsed_part) - set(fixture_numbers))
                if extra:
                    mismatches.append(f"extra numbers {extra}")
                result.checks.append(_check(
                    "answer_key", not mismatches,
                    f"{len(fixture_numbers)} answers match variants "
                    f"(key {key_sha[:12]})" if not mismatches else
                    "; ".join(mismatches[:4])))
                evidence["answers_checked"] = len(fixture_numbers)

    # -- listening audio / transcript -----------------------------------
    if entry["skill"] == spec.LISTENING:
        part_spec = spec.part(entry["level"], entry["paper"], entry["part"])
        part_count = len(spec.level(entry["level"]).papers[entry["paper"] - 1].parts)
        expected_files = entry.get("audio_files") or []
        missing = [f for f in expected_files if not (samples_dir / f).exists()]
        if missing:
            result.checks.append(Check(
                "audio", BLOCKED, f"missing audio {missing}"))
        else:
            all_audio = sorted(p.name for p in samples_dir.glob(
                f"{entry['level']}-*.mp3"))
            # only files for this set belong to the paper; school sets use
            # other naming; restrict to the fixture's naming family
            prefix = entry["level"]
            candidates = sorted(p.name for p in samples_dir.glob(f"{prefix}-*.mp3"))
            assigned = cp.audio_files_for_part(candidates, part_count,
                                               entry["part"])
            plan = cp.audio_plan(candidates, part_count, entry["part"],
                                 fixture_numbers)
            duration_problems = []
            for name in expected_files:
                want = entry.get("audio_durations", {}).get(name)
                try:
                    got = mp3_duration(samples_dir / name)
                except Exception as exc:
                    duration_problems.append(f"{name}: {exc}")
                    continue
                if want is None or abs(got - want) > 0.5:
                    duration_problems.append(f"{name}: {got}s != {want}s")
            ok = (assigned == expected_files and not duration_problems
                  and len(plan) == len(fixture_numbers))
            result.checks.append(_check(
                "audio", ok,
                f"{expected_files[0]}" + (f" +{len(expected_files) - 1}"
                                          if len(expected_files) > 1 else "")
                + f", {len(fixture_numbers)} questions mapped"
                if ok else
                f"assigned {assigned} != {expected_files}; "
                + "; ".join(duration_problems[:3])))
            evidence["audio_files"] = expected_files
        transcript = entry.get("transcript_file")
        if not transcript:
            result.checks.append(Check(
                "transcript", BLOCKED,
                "authorised audioscript not present in the sample set"))
        else:
            script_path = samples_dir / transcript
            if not script_path.exists():
                result.checks.append(Check(
                    "transcript", BLOCKED, f"missing {transcript}"))
            else:
                script_sha = _sha256(script_path)
                if script_sha != entry.get("transcript_sha256"):
                    result.checks.append(Check(
                        "transcript", FAILED,
                        f"script sha256 mismatch for {transcript}"))
                else:
                    ends = cached(
                        ("script", transcript),
                        lambda: cp.parse_transcript_end_pages(
                            cp.load_pdf_pages(script_path)))
                    want = entry.get("transcript_end_page")
                    ok = want is not None and ends.get(entry["part"]) == want
                    result.checks.append(_check(
                        "transcript", ok,
                        f"{transcript} Part {entry['part']} ends p{want}"
                        if ok else
                        f"end page {ends.get(entry['part'])} != {want}"))
                    evidence["transcript_end_page"] = ends.get(entry["part"])
    return result


def accept_all(samples_dir: Path | str | None = None, *,
               fixture: Path | str | None = None) -> dict:
    """Run all 47 specimens and build the report payload."""
    samples_dir = Path(samples_dir) if samples_dir else DEFAULT_SAMPLES
    data = load_fixture(fixture)
    caches: dict = {}
    results: list[SpecimenResult] = []
    for entry in data["parts"]:
        results.append(accept_specimen(entry, samples_dir, caches=caches))
    counts = {PASSED: 0, FAILED: 0, BLOCKED: 0}
    levels: dict[str, dict] = {}
    for res in results:
        counts[res.status] += 1
        block = levels.setdefault(res.level, {PASSED: 0, FAILED: 0,
                                              BLOCKED: 0, "total": 0})
        block[res.status] += 1
        block["total"] += 1
    report = {
        "schema": 1,
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "samples_dir": str(samples_dir),
        "total": len(results),
        "passed": counts[PASSED],
        "failed": counts[FAILED],
        "blocked": counts[BLOCKED],
        "all_passed": counts[PASSED] == len(results) == spec.TOTAL_PARTS,
        "levels": levels,
        "specimens": [r.to_dict() for r in results],
    }
    return report


def write_report(report: dict, out_dir: Path | str) -> tuple[Path, Path]:
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    json_path = out_dir / "specimens_report.json"
    md_path = out_dir / "specimens_report.md"
    json_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n",
                         encoding="utf-8")
    lines = [
        "# 剑桥 47 题型标准样本验收报告",
        "",
        f"生成时间：{report['generated_at']}",
        f"样本目录：`{report['samples_dir']}`",
        f"通过：{report['passed']}/{report['total']}，"
        f"失败：{report['failed']}，阻塞：{report['blocked']}",
        "",
        "| 级别 | 通过 | 失败 | 阻塞 | 合计 |",
        "| --- | --- | --- | --- | --- |",
    ]
    for level_id, block in report["levels"].items():
        lines.append(
            f"| {level_id.upper()} | {block['passed']} | {block['failed']} | "
            f"{block['blocked']} | {block['total']} |")
    lines += ["", "## 阻塞项", ""]
    blocked = [s for s in report["specimens"] if s["status"] == BLOCKED]
    if blocked:
        for s in blocked:
            reasons = [f"{c['name']}: {c['detail']}" for c in s["checks"]
                       if c["status"] == BLOCKED]
            lines.append(f"- {s['id']} ({s['skill']}): " + "; ".join(reasons))
    else:
        lines.append("- 无")
    lines += ["", "## 失败项", ""]
    failed = [s for s in report["specimens"] if s["status"] == FAILED]
    if failed:
        for s in failed:
            reasons = [f"{c['name']}: {c['detail']}" for c in s["checks"]
                       if c["status"] == FAILED]
            lines.append(f"- {s['id']} ({s['skill']}): " + "; ".join(reasons))
    else:
        lines.append("- 无")
    lines += ["", "## 逐项结果", "",
              "| 题型 | 技能 | 状态 | 页 | 选项 | 检查项 |",
              "| --- | --- | --- | --- | --- | --- |"]
    for s in report["specimens"]:
        checks = ", ".join(f"{c['name']}={c['status']}" for c in s["checks"])
        pages = s["evidence"].get("pages", "")
        lines.append(
            f"| {s['id']} | {s['skill']} | {s['status']} | {pages} | "
            f"{s['evidence'].get('choices', '')} | {checks} |")
    md_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return json_path, md_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--samples", type=Path, default=DEFAULT_SAMPLES)
    parser.add_argument("--fixture", type=Path, default=FIXTURE)
    parser.add_argument("--out", type=Path,
                        default=Path(".tmp/cambridge/acceptance"))
    args = parser.parse_args(argv)
    report = accept_all(args.samples, fixture=args.fixture)
    json_path, md_path = write_report(report, args.out)
    print(f"specimens {report['passed']}/{report['total']} passed, "
          f"{report['blocked']} blocked, {report['failed']} failed")
    print(f"report: {json_path}")
    return 0 if report["all_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())