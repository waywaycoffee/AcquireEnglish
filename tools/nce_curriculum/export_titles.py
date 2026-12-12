#!/usr/bin/env python3
"""Export compact NCE lesson titles for API + Flutter asset."""

from __future__ import annotations

import json
from pathlib import Path


def main() -> None:
    root = Path("services/api/data/curriculum/nce")
    out: dict = {"version": 1, "books": {}}
    for book in (1, 2, 3, 4):
        index_path = root / f"book{book}" / "book.json"
        if not index_path.is_file():
            out["books"][str(book)] = []
            continue
        index = json.loads(index_path.read_text(encoding="utf-8"))
        rows = []
        for row in index.get("lessons") or []:
            lesson = int(row.get("lesson") or 0)
            rows.append(
                {
                    "lesson": lesson,
                    "title": row.get("title") or f"Lesson {lesson}",
                    "titleZh": row.get("title_zh") or "",
                    "hasText": bool(row.get("has_text")),
                    "unit": row.get("unit"),
                }
            )
        out["books"][str(book)] = rows
    path = root / "lesson_titles.json"
    text = json.dumps(out, ensure_ascii=False, indent=2) + "\n"
    path.write_text(text, encoding="utf-8")
    asset_dir = Path("apps/mobile/assets/curriculum")
    asset_dir.mkdir(parents=True, exist_ok=True)
    (asset_dir / "nce_lesson_titles.json").write_text(text, encoding="utf-8")
    print(f"wrote {path} ({path.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
