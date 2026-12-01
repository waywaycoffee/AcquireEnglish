#!/usr/bin/env python3
"""Stage a TapBook offline package for ECS media/reading/tapbooks/."""

from __future__ import annotations

import argparse
import json
import re
import shutil
from datetime import datetime, timezone
from pathlib import Path


def slug_book_id(title: str, *, explicit: str | None = None) -> str:
    if explicit and explicit.strip():
        return explicit.strip()
    slug = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
    slug = slug or "tapbook"
    if not slug.startswith("tap-"):
        slug = f"tap-{slug}"
    return slug[:80]


def export_package(
    source_dir: Path,
    output_dir: Path,
    *,
    book_id: str | None = None,
    level: str = "A1",
    license_note: str = "",
    category: str = "",
    series: str = "",
) -> dict:
    source_dir = source_dir.resolve()
    book_json_path = source_dir / "book.json"
    if not book_json_path.is_file():
        raise FileNotFoundError(f"missing book.json under {source_dir}")

    book = json.loads(book_json_path.read_text(encoding="utf-8"))
    title = str(book.get("title") or "Untitled").strip()
    resolved_id = slug_book_id(title, explicit=book_id)
    target = output_dir / resolved_id
    if target.exists():
        shutil.rmtree(target)
    target.mkdir(parents=True)

    for sub in ("assets", "audio"):
        src = source_dir / sub
        if src.is_dir():
            shutil.copytree(src, target / sub)

    book = dict(book)
    book.setdefault("schemaVersion", 1)
    book["level"] = level
    book["built_at"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    book["pipeline"] = "tapbook"
    if series.strip():
        book["series"] = series.strip()
    if category.strip():
        book["category"] = category.strip()
    if license_note.strip():
        book["license_note"] = license_note.strip()

    (target / "book.json").write_text(
        json.dumps(book, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    cover_src: Path | None = None
    for page in book.get("pages") or []:
        if not isinstance(page, dict):
            continue
        rel = str(page.get("image") or "").strip()
        if rel:
            candidate = source_dir / Path(*rel.split("/"))
            if candidate.is_file():
                cover_src = candidate
                break
    if cover_src is not None:
        shutil.copy2(cover_src, target / "cover.jpg")

    catalog_entry = {
        "book_id": resolved_id,
        "title": title,
        "level": level,
        "page_count": len(book.get("pages") or []),
        "cover_relpath": "cover.jpg" if (target / "cover.jpg").is_file() else None,
        "built_at": book["built_at"],
        "pipeline": "tapbook",
        "license_note": book.get("license_note"),
    }
    if book.get("series"):
        catalog_entry["series"] = book["series"]
    if book.get("category"):
        catalog_entry["category"] = book["category"]
    sidecar = {
        "book_id": resolved_id,
        "catalog_entry": catalog_entry,
        "source_dir": str(source_dir),
    }
    (target / "manifest.ae.json").write_text(
        json.dumps(sidecar, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return sidecar


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "source_dir",
        type=Path,
        help="TapBook package root (book.json + assets/ + audio/)",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("services/api/media/reading/tapbooks"),
        help="Staging root for tapbooks",
    )
    parser.add_argument("--book-id", type=str, default="")
    parser.add_argument("--level", type=str, default="A1")
    parser.add_argument("--license-note", type=str, default="")
    parser.add_argument("--category", type=str, default="")
    parser.add_argument(
        "--series",
        default="",
        help="Series ID (book-dash, oxford-reading-tree, heinemann, raz) or display name",
    )
    args = parser.parse_args()
    result = export_package(
        args.source_dir,
        args.output,
        book_id=args.book_id or None,
        level=args.level,
        license_note=args.license_note,
        category=args.category,
        series=args.series,
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()