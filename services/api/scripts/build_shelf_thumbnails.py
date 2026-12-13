"""Run from services/api with python -m scripts.build_shelf_thumbnails after ingest.

Only writes new, versioned shelf JPEGs next to local originals. No network
or database writes. Existing readers and uncached OSS-only titles keep cover_url.
"""
from __future__ import annotations

import os
from pathlib import Path
from tempfile import NamedTemporaryFile

import pymupdf

from app.routers import reading_tapbooks as books


def prepare(directory: Path, relative: str) -> int:
    source = directory / relative
    if not source.resolve().is_relative_to(directory.resolve()) or not source.is_file():
        return 0
    meta = source.stat()
    if meta.st_size < 100_000:
        return 0
    destination = directory / books.shelf_thumbnail_name(relative, meta)
    if destination.exists():
        return 0
    with pymupdf.open(source) as image:
        page = image[0]
        scale = min(1.0, 420 / page.rect.width, 640 / page.rect.height)
        jpeg = page.get_pixmap(matrix=pymupdf.Matrix(scale, scale), alpha=False).tobytes(
            "jpeg", jpg_quality=84
        )
    if not jpeg or len(jpeg) >= meta.st_size:
        return 0
    with NamedTemporaryFile(dir=directory, delete=False) as tmp:
        path = Path(tmp.name)
        try:
            tmp.write(jpeg)
            tmp.close()
            path.chmod(0o644)
            os.replace(path, destination)
        finally:
            path.unlink(missing_ok=True)
    return meta.st_size - len(jpeg)


def main() -> None:
    root = books._tapbooks_root()
    known = {row["book_id"]: row for row in books._load_catalog().get("books", [])
             if isinstance(row, dict) and row.get("book_id")}
    saved = count = failed = 0
    for directory in sorted(root.iterdir()):
        if not directory.is_dir() or directory.is_symlink():
            continue
        item = known.get(directory.name, {})
        preferred = item.get("cover_relpath") or item.get("cover") or "cover.jpg"
        try:
            relative = books._cover_relpath_for(directory.name, str(preferred))
            delta = prepare(directory, relative)
            count += int(delta > 0)
            saved += delta
        except Exception as exc:
            print(directory.name, exc)
            failed += 1
    print(f"generated={count} saved_bytes={saved} failed={failed}")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
