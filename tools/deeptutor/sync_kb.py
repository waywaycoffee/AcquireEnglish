#!/usr/bin/env python3
"""Export AcquireEnglish text corpus snippets for DeepTutor knowledge base.

Text only — no audio/video blobs. Run on the 5060 Ti sidecar machine.

Example:
  python tools/deeptutor/sync_kb.py --out-dir D:\\deeptutor-data\\kb\\ae_corpus
"""

from __future__ import annotations

import argparse
import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_SYLLABUS = _REPO / "services" / "api" / "data" / "syllabus"
_NCE = _REPO / "services" / "api" / "data" / "curriculum" / "nce"
_READING_SNIPPETS = _REPO / "services" / "api" / "data" / "reading_snippets"


def _safe_id(value: str) -> str:
    value = (value or "").strip()
    if not value or ".." in value or "/" in value or "\\" in value:
        raise ValueError(f"unsafe id: {value!r}")
    return value


def _sample_syllabus_books(
    out_dir: Path,
    *,
    max_books: int,
    words_per_book: int,
) -> list[dict]:
    books_dir = out_dir / "syllabus"
    books_dir.mkdir(parents=True, exist_ok=True)
    manifest: list[dict] = []
    if not _SYLLABUS.is_dir():
        return manifest

    files = sorted(
        p for p in _SYLLABUS.glob("*.json") if not p.name.startswith(".")
    )
    core_first = [p for p in files if "_core" in p.stem or p.stem.endswith("_core")]
    ordered = core_first + [p for p in files if p not in core_first]

    for path in ordered[:max_books]:
        try:
            raw = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(raw, dict):
            continue
        book_id = _safe_id(str(raw.get("id") or path.stem))
        words = raw.get("words") or []
        sample: list[dict] = []
        for row in words[:words_per_book]:
            if isinstance(row, dict):
                w = str(row.get("word") or "").strip()
                g = str(row.get("gloss") or "").strip()
            else:
                w = str(row).strip()
                g = ""
            if w:
                sample.append({"word": w, "gloss": g[:400]})
        payload = {
            "id": book_id,
            "title": str(raw.get("title") or book_id),
            "exam_tag": str(raw.get("examTag") or ""),
            "word_sample": sample,
            "source": "acquireenglish/syllabus",
        }
        target = books_dir / f"{book_id}.json"
        target.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        manifest.append(
            {"kind": "syllabus", "id": book_id, "path": str(target.relative_to(out_dir))}
        )
    return manifest


def _sample_nce_text(out_dir: Path, *, max_lessons: int) -> list[dict]:
    nce_dir = out_dir / "nce"
    nce_dir.mkdir(parents=True, exist_ok=True)
    manifest: list[dict] = []
    if not _NCE.is_dir():
        return manifest

    lessons = sorted(_NCE.glob("book*/lessons/*.json"))[:max_lessons]
    for path in lessons:
        try:
            raw = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(raw, dict):
            continue
        title = str(raw.get("title") or path.stem)
        lines: list[str] = []
        for seg in raw.get("segments") or []:
            if not isinstance(seg, dict):
                continue
            en = str(seg.get("en") or "").strip()
            if en:
                lines.append(en)
        if not lines:
            continue
        slug = re.sub(r"[^a-zA-Z0-9_.-]+", "_", path.as_posix())[-80:]
        target = nce_dir / f"{slug}.txt"
        target.write_text("\n".join(lines[:80]), encoding="utf-8")
        manifest.append(
            {
                "kind": "nce_lesson",
                "id": title,
                "path": str(target.relative_to(out_dir)),
            }
        )
    return manifest


def _sample_reading_snippets(out_dir: Path) -> list[dict]:
    read_dir = out_dir / "reading"
    read_dir.mkdir(parents=True, exist_ok=True)
    manifest: list[dict] = []
    if not _READING_SNIPPETS.is_dir():
        readme = read_dir / "README.txt"
        readme.write_text(
            "No packaged reading_snippets in repo; sync syllabus/NCE only.\n",
            encoding="utf-8",
        )
        return manifest

    for path in sorted(_READING_SNIPPETS.glob("**/*")):
        if not path.is_file() or path.suffix.lower() not in {".txt", ".json", ".md"}:
            continue
        rel = path.relative_to(_READING_SNIPPETS)
        target = read_dir / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(path.read_text(encoding="utf-8", errors="replace"), encoding="utf-8")
        manifest.append(
            {
                "kind": "reading_snippet",
                "id": str(rel),
                "path": str(target.relative_to(out_dir)),
            }
        )
    return manifest


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path(os.environ.get("DEEPTUTOR_HOME", ".")) / "kb" / "ae_corpus",
        help="DeepTutor KB export folder (text only)",
    )
    parser.add_argument("--max-books", type=int, default=8)
    parser.add_argument("--words-per-book", type=int, default=120)
    parser.add_argument("--max-nce-lessons", type=int, default=24)
    args = parser.parse_args()

    out_dir = args.out_dir.expanduser().resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    items: list[dict] = []
    items.extend(
        _sample_syllabus_books(
            out_dir,
            max_books=args.max_books,
            words_per_book=args.words_per_book,
        )
    )
    items.extend(_sample_nce_text(out_dir, max_lessons=args.max_nce_lessons))
    items.extend(_sample_reading_snippets(out_dir))

    ingest_hint = (
        "On 5060 Ti (after export): "
        "`deeptutor kb ingest --path <out-dir>` or point DEEPTUTOR_HOME/kb at ae_corpus. "
        "Keys: tools/deeptutor/.env only."
    )
    manifest = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "repo": str(_REPO),
        "items": items,
        "deeptutor_cli_hint": ingest_hint,
        "ingest_commands": [
            f"deeptutor kb ingest --path {out_dir}",
            "deeptutor kb status",
        ],
    }
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"Exported {len(items)} text assets → {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())