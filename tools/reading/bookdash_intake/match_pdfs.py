"""Match available PDF files to the Book Dash intake list."""
import argparse
import json
import unicodedata
from collections import defaultdict
from pathlib import Path


def normalized(value):
    return "".join(
        char for char in unicodedata.normalize("NFKC", value).casefold()
        if char.isalnum()
    )


def match_pdfs(books, folder):
    index = defaultdict(set)
    for file in folder.rglob("*"):
        if file.is_file() and file.suffix.lower() == ".pdf":
            index[normalized(file.stem)].add(file.relative_to(folder).as_posix())

    report = []
    for book in books:
        matches = set()
        for key in ("slug", "title"):
            matches.update(index[normalized(book[key])])
        paths = sorted(matches)
        status = {0: "missing", 1: "matched"}.get(len(paths), "ambiguous")
        report.append({
            "slug": book["slug"],
            "title": book["title"],
            "category": book["category"],
            "series": book["series"],
            "status": status,
            "paths": paths,
        })
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    if not args.folder.is_dir():
        parser.error("folder must be an existing local PDF directory")
    candidates = Path(__file__).with_name("candidates.json")
    books = json.loads(candidates.read_text(encoding="utf-8"))
    print(json.dumps(match_pdfs(books, args.folder), ensure_ascii=False, indent=2))
