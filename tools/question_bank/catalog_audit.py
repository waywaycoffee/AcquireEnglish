"""Re-read ``cambridge_catalog.dart`` and diff it against ``spec.py``.

The Dart catalog is the product-side source of truth for paper shape. This
module parses just enough Dart to confirm that the transcription in ``spec.py``
did not drift, so the expected values never come from the parser under test.
"""

from __future__ import annotations

import re
from pathlib import Path

from . import spec

CATALOG = (
    Path(__file__).resolve().parents[2]
    / "apps/mobile/lib/features/cambridge/domain/cambridge_catalog.dart"
)

_FOCUS = re.compile(r"CambridgeFocus\.(\w+)")
_NUMBER = re.compile(r"\d+")


class DartParseError(ValueError):
    pass


def _skip_string(text: str, i: int) -> int:
    quote = text[i]
    i += 1
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            i += 2
            continue
        if ch == quote:
            return i + 1
        i += 1
    raise DartParseError("unterminated string")


def _skip_trivia(text: str, i: int) -> int:
    while i < len(text):
        ch = text[i]
        if ch.isspace():
            i += 1
        elif text.startswith("//", i):
            end = text.find("\n", i)
            i = len(text) if end < 0 else end + 1
        elif text.startswith("/*", i):
            end = text.find("*/", i)
            if end < 0:
                raise DartParseError("unterminated comment")
            i = end + 2
        else:
            return i
    return i


def _block_end(text: str, start: int) -> int:
    """Index just past the bracket group opened at ``start``."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [pairs[text[start]]]
    i = start + 1
    while i < len(text):
        i = _skip_trivia(text, i)
        if i >= len(text):
            break
        ch = text[i]
        if ch in "'\"":
            i = _skip_string(text, i)
            continue
        if ch in pairs:
            stack.append(pairs[ch])
        elif ch in ")]}":
            if ch != stack[-1]:
                raise DartParseError(f"unbalanced {ch!r}")
            stack.pop()
            if not stack:
                return i + 1
        i += 1
    raise DartParseError("unclosed bracket group")


def _split_top(text: str) -> list[str]:
    """Split on commas that sit at bracket depth zero."""
    parts: list[str] = []
    start = i = 0
    depth = 0
    while i < len(text):
        i = _skip_trivia(text, i)
        if i >= len(text):
            break
        ch = text[i]
        if ch in "'\"":
            i = _skip_string(text, i)
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append(text[start:i])
            start = i + 1
        i += 1
    tail = text[start:]
    if tail.strip():
        parts.append(tail)
    return [part.strip() for part in parts if part.strip()]


def _field(entry: str, name: str) -> str:
    pattern = re.compile(rf"(?<![\w.]){name}\s*:")
    match = pattern.search(entry)
    if not match:
        raise DartParseError(f"missing field {name!r} in {entry[:60]!r}")
    start = _skip_trivia(entry, match.end())
    rest = entry[start:]
    depth = 0
    i = 0
    while i < len(rest):
        ch = rest[i]
        if ch in "'\"":
            i = _skip_string(rest, i)
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            return rest[:i].strip()
        i += 1
    return rest.strip()


def _optional_int(entry: str, name: str, default: int = 0) -> int:
    """``questionCount`` is omitted on speaking papers, where it means 0."""
    try:
        return _int(_field(entry, name))
    except DartParseError:
        return default


def _string(value: str) -> str:
    pieces = [p for p in _split_adjacent_strings(value)]
    return "".join(pieces)


def _split_adjacent_strings(value: str) -> list[str]:
    out = []
    i = 0
    value = value.strip()
    while i < len(value):
        i = _skip_trivia(value, i)
        if i >= len(value):
            break
        if value[i] in "'\"":
            end = _skip_string(value, i)
            out.append(value[i + 1:end - 1])
            i = end
        else:
            break
    return out


def _int(value: str) -> int:
    match = _NUMBER.search(value)
    if not match:
        raise DartParseError(f"no number in {value!r}")
    return int(match.group())


def _minutes(label: str) -> int:
    numbers = [int(n) for n in _NUMBER.findall(label)]
    return max(numbers) if numbers else 0


def _entries(value: str, type_name: str) -> list[str]:
    """Inner entries of ``<TypeName>[ ... ]`` / ``<TypeName>(...)``."""
    start = value.find("[")
    if start < 0:
        start = value.find("(")
    if start < 0:
        raise DartParseError(f"no literal in {type_name} field")
    end = _block_end(value, start)
    inner = value[start + 1:end - 1]
    return _split_top(inner)


def parse_catalog(text: str) -> dict[str, dict]:
    """Return ``{level_id: {'code', 'papers': [...]}}`` from Dart source."""
    marker = "CambridgeLevel("
    levels: dict[str, dict] = {}
    cursor = 0
    while True:
        found = text.find(marker, cursor)
        if found < 0:
            break
        end = _block_end(text, found + len(marker) - 1)
        body = text[found + len(marker):end - 1]
        cursor = end
        if "CambridgeLevelId." not in body:
            # The class constructor ``const CambridgeLevel({required ...})``.
            continue
        raw_id = _field(body, "id")
        match = re.search(r"CambridgeLevelId\.(\w+)", raw_id)
        if not match:
            raise DartParseError("level without id")
        level_id = match.group(1)
        papers = []
        for order, paper_entry in enumerate(_entries(_field(body, "papers"),
                                                     "CambridgePaper"), start=1):
            papers.append({
                "index": order,
                "title": _string(_field(paper_entry, "title")),
                "minutes": _minutes(_string(_field(paper_entry, "minutesLabel"))),
                "question_count": _optional_int(paper_entry, "questionCount"),
                "parts": [
                    {
                        "index": order_part,
                        "title": _string(_field(part_entry, "title")),
                        "focus": _FOCUS.search(_field(part_entry, "focus")).group(1),
                        "questions": _optional_int(part_entry, "questions"),
                    }
                    for order_part, part_entry in enumerate(
                        _entries(_field(paper_entry, "parts"), "CambridgePart"),
                        start=1,
                    )
                ],
            })
        levels[level_id] = {"code": _string(_field(body, "code")),
                            "papers": papers}
    if not levels:
        raise DartParseError("no CambridgeLevel blocks found")
    return levels


def read_catalog(path: Path = CATALOG) -> dict[str, dict]:
    return parse_catalog(Path(path).read_text(encoding="utf-8"))


def differences(catalog: dict[str, dict] | None = None) -> list[str]:
    """Human-readable mismatches between the Dart catalog and ``spec.py``."""
    catalog = read_catalog() if catalog is None else catalog
    problems: list[str] = []
    missing = set(spec.LEVELS) - set(catalog)
    extra = set(catalog) - set(spec.LEVELS)
    problems += [f"level {name} only in spec" for name in sorted(missing)]
    problems += [f"level {name} only in catalog" for name in sorted(extra)]
    for level_id, expected in spec.LEVELS.items():
        actual = catalog.get(level_id)
        if not actual:
            continue
        if actual["code"] != expected.code:
            problems.append(
                f"{level_id}: code {actual['code']!r} != {expected.code!r}")
        if len(actual["papers"]) != len(expected.papers):
            problems.append(
                f"{level_id}: {len(actual['papers'])} papers != "
                f"{len(expected.papers)}")
            continue
        for paper, actual_paper in zip(expected.papers, actual["papers"]):
            where = f"{level_id} paper {paper.index}"
            if actual_paper["title"] != paper.title:
                problems.append(
                    f"{where}: title {actual_paper['title']!r} != {paper.title!r}")
            if actual_paper["minutes"] != paper.minutes:
                problems.append(
                    f"{where}: minutes {actual_paper['minutes']} != {paper.minutes}")
            if actual_paper["question_count"] != paper.question_count:
                problems.append(
                    f"{where}: questionCount {actual_paper['question_count']} != "
                    f"{paper.question_count}")
            if len(actual_paper["parts"]) != len(paper.parts):
                problems.append(
                    f"{where}: {len(actual_paper['parts'])} parts != "
                    f"{len(paper.parts)}")
                continue
            for part, actual_part in zip(paper.parts, actual_paper["parts"]):
                spot = f"{where} part {part.index}"
                if actual_part["title"] != part.title:
                    problems.append(
                        f"{spot}: title {actual_part['title']!r} != {part.title!r}")
                if actual_part["focus"] != part.focus:
                    problems.append(
                        f"{spot}: focus {actual_part['focus']} != {part.focus}")
                if actual_part["questions"] != part.questions:
                    problems.append(
                        f"{spot}: questions {actual_part['questions']} != "
                        f"{part.questions}")
    return problems


def main() -> int:
    problems = differences()
    if problems:
        print("\n".join(problems))
        return 1
    print(f"catalog ok: {len(spec.LEVELS)} levels, {spec.TOTAL_PARTS} parts")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
