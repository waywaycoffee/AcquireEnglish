#!/usr/bin/env python3
"""Validate an authorized NCE Books 1–4 drop folder (no network, no scraping).

Usage:
  python tools/nce_curriculum/validate_drop.py --root docs/教材/新概念英语
  python tools/nce_curriculum/validate_drop.py --root /path/to/nce --strict
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

EXPECTED = {1: 144, 2: 96, 3: 60, 4: 48}
LESSON_JSON = re.compile(r"^(\d{1,3})\.json$", re.I)
LRC_PAIR = re.compile(r"^(\d{1,3})\.(mp3|lrc)$", re.I)


def _book_dir(root: Path, book: int) -> Path | None:
    for name in (f"book{book}", f"Book{book}", f"第{book}册", f"nce-book{book}"):
        path = root / name
        if path.is_dir():
            return path
    return None


def _scan_json_lessons(book_dir: Path) -> dict[int, Path]:
    found: dict[int, Path] = {}
    for folder in (book_dir / "lessons", book_dir):
        if not folder.is_dir():
            continue
        for path in folder.iterdir():
            m = LESSON_JSON.match(path.name)
            if not m or not path.is_file():
                continue
            found[int(m.group(1))] = path
    return found


def _scan_lrc_pairs(book_dir: Path) -> dict[int, dict[str, Path]]:
    found: dict[int, dict[str, Path]] = {}
    for path in book_dir.iterdir():
        m = LRC_PAIR.match(path.name)
        if not m or not path.is_file():
            continue
        num = int(m.group(1))
        found.setdefault(num, {})[m.group(2).lower()] = path
    return found


def _validate_lesson_json(path: Path, book: int, lesson: int) -> list[str]:
    errors: list[str] = []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return [f"{path}: {exc}"]
    if not isinstance(data, dict):
        return [f"{path}: root must be object"]
    if data.get("schemaVersion") != 1:
        errors.append(f"{path}: schemaVersion must be 1")
    if int(data.get("book") or 0) not in (0, book):
        errors.append(f"{path}: book field mismatch (want {book})")
    if int(data.get("lesson") or 0) not in (0, lesson):
        errors.append(f"{path}: lesson field mismatch (want {lesson})")
    sentences = data.get("sentences")
    if not isinstance(sentences, list) or not sentences:
        errors.append(f"{path}: sentences[] required")
    else:
        for i, row in enumerate(sentences):
            if not isinstance(row, dict) or not str(row.get("en") or "").strip():
                errors.append(f"{path}: sentences[{i}].en required")
    return errors


def validate(root: Path, *, strict: bool) -> int:
    if not root.is_dir():
        print(f"FAIL: root not found: {root}")
        return 2

    exit_code = 0
    for book, expected in EXPECTED.items():
        book_dir = _book_dir(root, book)
        if book_dir is None:
            print(f"Book {book}: MISSING directory (book{book}/ or 第{book}册/)")
            exit_code = 1
            continue

        json_lessons = _scan_json_lessons(book_dir)
        lrc_pairs = _scan_lrc_pairs(book_dir)
        present = sorted(set(json_lessons) | set(lrc_pairs))
        print(
            f"Book {book} ({book_dir.name}): "
            f"{len(present)}/{expected} lessons "
            f"(json={len(json_lessons)}, lrc/mp3={len(lrc_pairs)})"
        )

        if strict and len(present) < expected:
            print(f"  FAIL: need {expected} lessons")
            exit_code = 1

        for num, path in sorted(json_lessons.items()):
            for err in _validate_lesson_json(path, book, num):
                print(f"  FAIL: {err}")
                exit_code = 1

        for num, files in sorted(lrc_pairs.items()):
            if "lrc" not in files:
                print(f"  FAIL: {num:03d}.mp3 without {num:03d}.lrc")
                exit_code = 1
            if "mp3" not in files:
                print(f"  WARN: {num:03d}.lrc without {num:03d}.mp3 (text-only ok)")

    return exit_code


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        required=True,
        help="Drop root containing book1..book4 (or 第1册..)",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Fail unless every book has the full expected lesson count",
    )
    args = parser.parse_args()
    raise SystemExit(validate(args.root.expanduser(), strict=args.strict))


if __name__ == "__main__":
    main()
