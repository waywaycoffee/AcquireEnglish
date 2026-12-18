"""Offline scanned PDF review. Never replaces a source or marks a question accepted.

python -m tools.question_bank.scan_cache --cache .tmp/cambridge/ocr_help \
    --tessdata /path/to/tessdata .tmp/cambridge/samples/ket3-reading.pdf

Use the official tessdata_fast eng.traineddata. Keep the cache outside Git.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import tempfile
import warnings

from .cambridge_parse import Block, Line, PageLayout


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def generate(pdf, cache, tessdata):
    import pymupdf

    sha = digest(pdf)
    cache.mkdir(parents=True, exist_ok=True)
    target = cache / (sha + ".json")
    if target.exists():
        return target
    pages = []
    with pymupdf.open(pdf) as doc:
        for page in doc:
            scanned = len(page.get_text().strip()) < 40
            tp = (page.get_textpage_ocr(language="eng", full=True, dpi=180,
                                        tessdata=str(tessdata.resolve()))
                  if scanned else page.get_textpage())
            pages.append(dict(page=page.number + 1, width=page.rect.width,
                              height=page.rect.height, text=tp.extractText(),
                              words=tp.extractWORDS(),
                              source="tesseract" if scanned else "text"))
    data = dict(source=pdf.name, sha256=sha, pages=pages)
    with tempfile.NamedTemporaryFile(dir=cache, delete=False, mode="w",
                                     encoding="utf-8") as out:
        json.dump(data, out, ensure_ascii=False)
    Path(out.name).replace(target)
    return target


def layout(row, number):
    width, height = row["width"], row["height"]
    if row["page"] != number or not all(math.isfinite(x) and x > 0 for x in (width, height)):
        raise ValueError("invalid scan page")
    groups = {}
    for x0, y0, x1, y1, word, block, line, order in row["words"]:
        if not all(map(math.isfinite, (x0, x1, y0, y1))) or x1 < x0 or y1 < y0:
            raise ValueError("invalid word bounds")
        if x0 < 0 or x1 > width or y0 < 0 or y1 > height:
            warnings.warn(f"page {number}: OCR word outside page, check original")
            x0, y0 = max(0, x0), max(0, y0)
            x1, y1 = min(width, x1), min(height, y1)
            if x1 <= x0 or y1 <= y0:
                continue
        groups.setdefault((block, line), []).append((order, (word, x0, y0, x1, y1)))
    lines, blocks = [], []
    for group in groups.values():
        tokens = tuple(token for _, token in sorted(group))
        box = tuple(fn(t[i] for t in tokens)
                    for i, fn in enumerate((min, min, max, max), 1))
        text = " ".join(t[0] for t in tokens)
        lines.append(Line(number, box, text, tokens))
        blocks.append(Block(number, box, text, len(blocks)))
    return PageLayout(number, width, height, row["text"], blocks, lines,
                      source=row.get("source", "scan-review"), has_content=bool(lines))


def load_review_pages(pdf, cache):
    """Read hash-named files or the initial per-filename cache, checking provenance."""
    pdf, cache = Path(pdf), Path(cache)
    sha = digest(pdf)
    path = cache / (sha + ".json")
    if not path.exists():
        path = cache / (pdf.name + ".json")
    data = json.loads(path.read_text(encoding="utf-8"))
    if data["sha256"] != sha:
        raise ValueError("cache belongs to a different source")
    import pymupdf

    with pymupdf.open(pdf) as doc:
        if len(data["pages"]) != len(doc):
            raise ValueError("incomplete scan cache")
        result = []
        for page, row in zip(doc, data["pages"]):
            item = layout(row, page.number + 1)
            if abs(item.width - page.rect.width) > 0.1 or abs(item.height - page.rect.height) > 0.1:
                raise ValueError("scan dimensions differ from source")
            result.append(item)
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", required=True, type=Path)
    parser.add_argument("--tessdata", type=Path)
    parser.add_argument("pdf", type=Path, nargs="+")
    args = parser.parse_args()
    for filename in args.pdf:
        if args.tessdata:
            generate(filename, args.cache, args.tessdata)
        pages = load_review_pages(filename, args.cache)
        print(filename.name, len(pages), "pages", sum(len(p.lines) for p in pages), "lines")
