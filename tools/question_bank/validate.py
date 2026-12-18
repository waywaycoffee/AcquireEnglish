"""Structural validation of a Cambridge paper index against ``spec.py``.

The validator knows nothing about ``tools.cambridge.papers``. Feed it either a
published index (``mode='published'``, media are sha256 filenames) or a
candidate built in memory (``mode='candidate'``, pages are page numbers and
audio keeps its source filename).

It answers "is this set internally consistent and does it match the catalog
shape". It cannot answer "does the answer key match the real paper" - that
needs the proofreading records in ``items.py``.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from . import spec

PUBLISHED_MEDIA = re.compile(r"^[0-9a-f]{64}\.(?:jpg|mp3)$")
LETTERS = "ABCDEFGH"


@dataclass(frozen=True)
class Issue:
    severity: str  # 'error' | 'warning'
    scope: str  # 'level' | 'set' | 'paper' | 'part'
    where: str
    code: str
    message: str

    def line(self) -> str:
        return f"[{self.severity}] {self.where} {self.code}: {self.message}"


@dataclass
class Result:
    level: str
    issues: list[Issue] = field(default_factory=list)
    parts: dict[tuple[int, int], bool] = field(default_factory=dict)
    sets: list[str] = field(default_factory=list)
    objective_questions: int = 0

    @property
    def errors(self) -> list[Issue]:
        return [i for i in self.issues if i.severity == "error"]

    @property
    def warnings(self) -> list[Issue]:
        return [i for i in self.issues if i.severity == "warning"]

    @property
    def parts_total(self) -> int:
        return len(self.parts)

    @property
    def parts_ok(self) -> int:
        return sum(1 for ok in self.parts.values() if ok)

    @property
    def passed(self) -> bool:
        return not self.errors


def _media_ok(value: str, ext: str, mode: str) -> bool:
    if not isinstance(value, str) or not value:
        return False
    if mode == "published":
        return bool(PUBLISHED_MEDIA.fullmatch(value)) and value.endswith(ext)
    return value.endswith(ext)


def _page_ok(page, mode: str) -> bool:
    if mode == "published":
        return _media_ok(page, ".jpg", "published")
    if page == "scene":
        return True
    return isinstance(page, int) and page >= 1


def _check_keys(part: spec.PartSpec, keys, mode_value, mode: str) -> list[str]:
    problems: list[str] = []
    if not isinstance(keys, list):
        return ["keys is not a list"]
    expected = part.questions if part.questions else 1
    if len(keys) != expected:
        problems.append(f"{len(keys)} keys, expected {expected}")
    for i, key in enumerate(keys, start=1):
        if not isinstance(key, str) or not key.strip():
            problems.append(f"q{i} empty key")
            continue
        if key != key.strip():
            problems.append(f"q{i} key has outer spaces: {key!r}")
        variants = key.split("/")
        if any(not v.strip() for v in variants):
            problems.append(f"q{i} has an empty accepted variant: {key!r}")
        if not isinstance(mode_value, int):
            continue
        if mode_value > 0:
            if len(key) != 1 or key not in LETTERS[:mode_value]:
                problems.append(f"q{i} key {key!r} is not one of "
                                f"{LETTERS[:mode_value]}")
        elif mode_value == 0 and len(key) == 1 and key in LETTERS[:3]:
            problems.append(f"q{i} key {key!r} looks like a choice key but "
                            "the gap mode expects a word")
    return problems


def _allowed_modes(part: spec.PartSpec) -> tuple[int, ...]:
    if part.focus == spec.WRITING:
        return (spec.MODE_WRITING,)
    if part.focus == spec.SPEAKING:
        return (spec.MODE_SPEAKING,)
    return part.choice_set or (spec.MODE_GAP,)


def _mark(result: Result, paper: int, part: int, ok: bool) -> None:
    """A Part type passes only when every set passes that Part."""
    key = (paper, part)
    result.parts[key] = result.parts.get(key, True) and ok


def validate_index(level_id: str, data: dict, *, mode: str = "published",
                   expect_sets: int | None = None) -> Result:
    level_spec = spec.level(level_id)
    result = Result(level=level_id)
    if not isinstance(data, dict):
        result.issues.append(Issue("error", "level", level_id,
                                   "schema", "index is not an object"))
        return result
    if data.get("schema") != 1:
        result.issues.append(Issue("error", "level", level_id, "schema",
                                   f"schema {data.get('schema')!r} != 1"))
    if data.get("level") != level_id:
        result.issues.append(Issue("error", "level", level_id, "level",
                                   f"level {data.get('level')!r} != "
                                   f"{level_id!r}"))
    sets = data.get("sets")
    if not isinstance(sets, list) or not sets:
        result.issues.append(Issue("error", "level", level_id, "sets",
                                   "sets missing or empty"))
        return result
    wanted = level_spec.set_count if expect_sets is None else expect_sets
    if len(sets) != wanted:
        result.issues.append(Issue("error", "level", level_id, "sets",
                                   f"{len(sets)} sets, expected {wanted}"))

    seen_ids: set[str] = set()
    seen_names: set[str] = set()
    media_owner: dict[str, list[str]] = {}
    for position, entry in enumerate(sets, start=1):
        code = entry.get("id") if isinstance(entry, dict) else None
        where = f"{level_id} set {position}" + (f" ({code})" if code else "")
        if not isinstance(entry, dict):
            result.issues.append(Issue("error", "set", where, "shape",
                                       "set is not an object"))
            continue
        if not isinstance(code, str) or not code.startswith(level_id):
            result.issues.append(Issue("error", "set", where, "id",
                                       f"bad set id {code!r}"))
        elif code in seen_ids:
            result.issues.append(Issue("error", "set", where, "id",
                                       f"duplicate set id {code!r}"))
        else:
            seen_ids.add(code)
            result.sets.append(code)
        name = entry.get("name")
        if not isinstance(name, str) or not name.strip():
            result.issues.append(Issue("error", "set", where, "name",
                                       "empty set name"))
        elif name in seen_names:
            result.issues.append(Issue("error", "set", where, "name",
                                       f"duplicate set name {name!r}"))
        else:
            seen_names.add(name)
        papers = entry.get("papers")
        if not isinstance(papers, list) or len(papers) != len(level_spec.papers):
            result.issues.append(Issue(
                "error", "set", where, "papers",
                f"{len(papers) if isinstance(papers, list) else 0} papers, "
                f"expected {len(level_spec.papers)}"))
            continue
        for paper_spec, row in zip(level_spec.papers, papers):
            _check_paper(result, level_spec, paper_spec, where, row, mode,
                          media_owner)

    for filename, owners in sorted(media_owner.items()):
        if len(set(owners)) > 1:
            result.issues.append(Issue(
                "warning", "level", level_id, "duplicate-media",
                f"{filename[:12]}… used by {' and '.join(sorted(set(owners)))}"))
    expected = level_spec.set_count * level_spec.objective_questions
    if result.objective_questions not in (0, expected):
        result.issues.append(Issue(
            "error", "level", level_id, "objective",
            f"{result.objective_questions} objective items, expected {expected}"))
    return result


def _check_paper(result: Result, level_spec: spec.LevelSpec,
                 paper_spec: spec.PaperSpec, set_where: str, row,
                 mode: str, media_owner: dict[str, list[str]]) -> None:
    where = f"{set_where} paper {paper_spec.index} ({paper_spec.title})"
    if not isinstance(row, dict):
        result.issues.append(Issue("error", "paper", where, "shape",
                                   "paper is not an object"))
        return
    minutes = row.get("minutes")
    if not isinstance(minutes, int) or isinstance(minutes, bool):
        result.issues.append(Issue("error", "paper", where, "minutes",
                                   f"minutes {minutes!r} is not an int"))
    elif not 0 < minutes <= spec.MAX_MINUTES:
        result.issues.append(Issue("error", "paper", where, "minutes",
                                   f"{minutes} outside 1..{spec.MAX_MINUTES}"))
    elif minutes < paper_spec.minutes:
        result.issues.append(Issue(
            "error", "paper", where, "minutes",
            f"{minutes} shorter than the catalog's {paper_spec.minutes}"))

    audio = row.get("audio")
    if not isinstance(audio, list):
        result.issues.append(Issue("error", "paper", where, "audio",
                                   "audio is not a list"))
        audio = []
    if paper_spec.has_audio and not audio and mode == "published":
        result.issues.append(Issue("error", "paper", where, "audio",
                                   "listening paper without audio"))
    if not paper_spec.has_audio and audio:
        result.issues.append(Issue("error", "paper", where, "audio",
                                   "non-listening paper carries audio"))
    for track in audio:
        if not _media_ok(track, ".mp3", mode):
            result.issues.append(Issue("error", "paper", where, "audio",
                                       f"bad audio reference {track!r}"))

    script = row.get("script", [])
    if not isinstance(script, list):
        result.issues.append(Issue("error", "paper", where, "script",
                                   "script is not a list"))
        script = []
    if script and not paper_spec.has_audio:
        result.issues.append(Issue("error", "paper", where, "script",
                                   "script on a non-listening paper"))
    for page in script:
        if not _media_ok(page, ".jpg", mode):
            result.issues.append(Issue("error", "paper", where, "script",
                                       f"bad script page {page!r}"))

    sections = row.get("sections")
    if not isinstance(sections, list) or len(sections) != len(paper_spec.parts):
        result.issues.append(Issue(
            "error", "paper", where, "sections",
            f"{len(sections) if isinstance(sections, list) else 0} sections, "
            f"expected {len(paper_spec.parts)}"))
        for part_spec in paper_spec.parts:
            _mark(result, paper_spec.index, part_spec.index, False)
        return

    seen_task = False
    last_page = 0
    for part_spec, section in zip(paper_spec.parts, sections):
        spot = f"{where} part {part_spec.index}"
        ok = True
        if not isinstance(section, dict):
            result.issues.append(Issue("error", "part", spot, "shape",
                                       "section is not an object"))
            _mark(result, paper_spec.index, part_spec.index, False)
            continue
        mode_value = section.get("mode")
        if not isinstance(mode_value, int) or isinstance(mode_value, bool):
            result.issues.append(Issue("error", "part", spot, "mode",
                                       f"mode {mode_value!r} is not an int"))
            mode_value = None
            ok = False
        elif mode_value < -2 or mode_value > 8:
            result.issues.append(Issue("error", "part", spot, "mode",
                                       f"mode {mode_value} outside -2..8"))
            ok = False
        elif mode_value not in _allowed_modes(part_spec):
            allowed = " or ".join(str(n) for n in _allowed_modes(part_spec))
            result.issues.append(Issue(
                "error", "part", spot, "mode",
                f"mode {mode_value}, expected {allowed} for "
                f"{part_spec.title}"))
            ok = False
        if part_spec.mode == spec.MODE_WRITING:
            seen_task = True
        elif part_spec.mode != spec.MODE_SPEAKING and seen_task:
            result.issues.append(Issue(
                "warning", "part", spot, "order",
                "objective part follows a writing part"))

        for problem in _check_keys(part_spec, section.get("keys"), mode_value,
                                   mode):
            result.issues.append(Issue("error", "part", spot, "keys", problem))
            ok = False
        if isinstance(mode_value, int) and part_spec.mode >= 0:
            result.objective_questions += len(section.get("keys") or [])

        pages = section.get("pages")
        if not isinstance(pages, list):
            result.issues.append(Issue("error", "part", spot, "pages",
                                       "pages is not a list"))
            ok = False
            pages = []
        if part_spec.mode == spec.MODE_SPEAKING:
            for page in pages:
                if page != "scene" and not _page_ok(page, mode):
                    result.issues.append(Issue(
                        "error", "part", spot, "pages",
                        f"bad speaking page {page!r}"))
                    ok = False
        elif not pages:
            result.issues.append(Issue("error", "part", spot, "pages",
                                       "no page image"))
            ok = False
        else:
            for page in pages:
                if not _page_ok(page, mode):
                    result.issues.append(Issue(
                        "error", "part", spot, "pages",
                        f"bad page reference {page!r}"))
                    ok = False
                    continue
                if mode == "published":
                    owner = f"{set_where} paper {paper_spec.index} part " \
                            f"{part_spec.index}"
                    media_owner.setdefault(page, []).append(owner)
                elif isinstance(page, int):
                    if page < last_page:
                        result.issues.append(Issue(
                            "warning", "part", spot, "page-order",
                            f"page {page} comes after page {last_page}"))
                    last_page = page
        _mark(result, paper_spec.index, part_spec.index, ok)

