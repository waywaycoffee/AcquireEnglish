#!/usr/bin/env python3
"""Fill remaining NCE lesson gaps from the authorized local drop.

Runs after ``extract_licensed_drop.py``:
- Book2: distinctive opening / fill-blank recovery
- Book1: Tesseract OCR of scanned student PDF for missing lessons
- Discovers Book3 if present (none in current drop)
- Never scrapes the network; never embeds audio into the APK
"""

from __future__ import annotations

import argparse
import io
import json
import os
import re
import unicodedata
from pathlib import Path

EXPECTED = {1: 144, 2: 96, 3: 60, 4: 48}


def _clean(text: str) -> str:
    text = unicodedata.normalize("NFKC", text or "")
    text = text.replace("\u00a0", " ").replace("\t", " ")
    return re.sub(r"[ \u3000]+", " ", text).strip()


def _is_mostly_en(text: str) -> bool:
    letters = sum(c.isalpha() for c in text)
    cjk = sum(1 for c in text if "\u4e00" <= c <= "\u9fff")
    return letters >= 2 and cjk * 2 < letters


def _fill_blank_restore(text: str) -> str:
    text = re.sub(r"\s*\([^)]{1,40}\)", "", text)
    return _clean(re.sub(r"\s{2,}", " ", text))


def _split_sentences(text: str) -> list[str]:
    text = _clean(text)
    if not text:
        return []
    parts = re.split(r"(?<=[.!?…])\s+(?=[\"'“‘A-Z])|(?<=[。！？])\s*", text)
    return [_clean(p) for p in parts if _clean(p)]


def _write_lesson(api_out: Path, book: int, lesson: int, *, title: str, sentences: list[dict], source: str) -> None:
    folder = api_out / f"book{book}" / "lessons"
    folder.mkdir(parents=True, exist_ok=True)
    payload = {
        "schemaVersion": 1,
        "book": book,
        "lesson": lesson,
        "title": title or f"Lesson {lesson}",
        "titleZh": "",
        "mode": "segments",
        "langMode": "en",
        "sentences": sentences,
        "source": source,
    }
    (folder / f"{lesson:03d}.json").write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def _rewrite_book_index(api_out: Path, book: int) -> dict:
    expected = EXPECTED[book]
    lessons_dir = api_out / f"book{book}" / "lessons"
    lessons = []
    for num in range(1, expected + 1):
        path = lessons_dir / f"{num:03d}.json"
        title = f"Lesson {num}"
        title_zh = ""
        has_text = False
        sentence_count = 0
        if path.is_file():
            data = json.loads(path.read_text(encoding="utf-8"))
            title = str(data.get("title") or title)
            title_zh = str(data.get("titleZh") or "")
            sents = data.get("sentences") or []
            has_text = bool(sents)
            sentence_count = len(sents)
        lessons.append(
            {
                "seq": num,
                "lesson": num,
                "unit": ((num - 1) // {1: 12, 2: 8, 3: 6, 4: 6}[book]) + 1,
                "title": title,
                "title_zh": title_zh,
                "has_text": has_text,
                "sentence_count": sentence_count,
                "lesson_rel": f"lessons/{num:03d}.json" if has_text else None,
            }
        )
    index = {
        "book_id": f"nce-book{book}",
        "book_number": book,
        "lesson_count_expected": expected,
        "lesson_count_with_text": sum(1 for row in lessons if row["has_text"]),
        "has_media": False,
        "audio_namespace": f"media/reading/nce/nce-book{book}/audio",
        "lessons": lessons,
    }
    book_dir = api_out / f"book{book}"
    book_dir.mkdir(parents=True, exist_ok=True)
    (book_dir / "book.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return index


def _missing(api_out: Path, book: int) -> list[int]:
    idx_path = api_out / f"book{book}" / "book.json"
    if not idx_path.is_file():
        return list(range(1, EXPECTED[book] + 1))
    idx = json.loads(idx_path.read_text(encoding="utf-8"))
    return [r["lesson"] for r in idx.get("lessons") or [] if not r.get("has_text")]


def fill_book2(drop: Path, api_out: Path) -> int:
    from docx import Document

    docx = next(drop.rglob("*第二册学生*.docx"), None)
    if docx is None or not docx.is_file():
        return 0
    paras = [_clean(p.text) for p in Document(str(docx)).paragraphs]
    openings = {
        34: "Dan Robinson has been worried all week",
        58: "The tiny village of Frinley",
        84: "Busmen have decided to go on strike next week",
        28: "Jasper White is one of those rare people",
        67: "Haroun Tazieff, the Polish scientist",
    }
    stop = re.compile(
        r"^(New words and expressions|Notes on the text|参考译文|Summary writing|"
        r"Key structures|Exercises|Multiple choice|Special difficulties)",
        re.I,
    )
    filled = 0
    missing = set(_missing(api_out, 2))
    for num, opening in openings.items():
        if num not in missing:
            continue
        opening_l = opening.lower()
        for i, raw in enumerate(paras):
            if i < 200 or opening_l not in raw.lower():
                continue
            en_paras = []
            for j in range(i, min(len(paras), i + 12)):
                cur = paras[j]
                if not cur or stop.match(cur):
                    break
                if _is_mostly_en(cur) and len(cur) > 20:
                    en_paras.append(_fill_blank_restore(cur))
            en_lines: list[str] = []
            for para in en_paras:
                en_lines.extend(_split_sentences(para))
            if len(en_lines) < 1:
                break
            sentences = [{"id": str(k), "en": s, "cn": ""} for k, s in enumerate(en_lines)]
            _write_lesson(
                api_out,
                2,
                num,
                title=f"Lesson {num}",
                sentences=sentences,
                source="student_docx_opening",
            )
            filled += 1
            print(f"  B2 L{num}: filled from opening ({len(sentences)} sents)")
            break
    if filled:
        _rewrite_book_index(api_out, 2)
    return filled


def _ocr_page(page) -> str:
    import pytesseract
    from PIL import Image

    tess = Path(r"C:\Program Files\Tesseract-OCR\tesseract.exe")
    if tess.is_file():
        pytesseract.pytesseract.tesseract_cmd = str(tess)
        os.environ["PATH"] = str(tess.parent) + os.pathsep + os.environ.get("PATH", "")
    pix = page.get_pixmap(dpi=160)
    img = Image.open(io.BytesIO(pix.tobytes("png")))
    return pytesseract.image_to_string(img, lang="eng")


def _en_from_ocr(text: str) -> list[str]:
    lines = []
    for raw in text.splitlines():
        line = _clean(raw)
        if not line:
            continue
        if re.match(r"^Lesson\s*\d*", line, re.I):
            # keep title-ish remainder only if short dialogue follows later
            continue
        if re.match(r"^(Listen to the tape|New words|Notes on the text|Written)", line, re.I):
            break
        if re.match(r"^[\[\]\|\\\/_\-=.~`]+$", line):
            continue
        if line.count("/") >= 2:
            continue
        if _is_mostly_en(line) and len(line) >= 2:
            lines.append(line)
    return lines


def fill_book1_ocr(drop: Path, api_out: Path) -> int:
    import pymupdf

    pdf = next(drop.rglob("*第一册学生*.pdf"), None)
    if pdf is None or not pdf.is_file():
        print("  B1 PDF not found for OCR")
        return 0
    missing = _missing(api_out, 1)
    if not missing:
        return 0
    doc = pymupdf.open(str(pdf))
    filled = 0
    print(f"  OCR Book1 PDF for {len(missing)} missing lessons…")
    for num in missing:
        hint = 2 * (num + 1)
        ocr_text = ""
        found_page = None
        for delta in (0, -2, 2, -4, 4, -6, 6, -1, 1, -8, 8, -10, 10):
            page_i = hint + delta
            if page_i < 0 or page_i >= doc.page_count:
                continue
            try:
                text = _ocr_page(doc[page_i])
            except Exception as exc:  # noqa: BLE001
                print(f"  OCR fail L{num} p{page_i}: {exc}")
                continue
            if re.search(rf"Lesson\s*!?\s*{num}\b", text, re.I) or (
                num == 1 and "Excuse me" in text and page_i <= 6
            ):
                # Prefer the dialogue page (not only New words page)
                if re.search(r"New words and expressions", text, re.I) and not re.search(
                    r"Listen to the tape|Excuse me|Yes, it is", text, re.I
                ):
                    continue
                found_page = page_i
                ocr_text = text
                break
        if found_page is None:
            continue
        en_lines = _en_from_ocr(ocr_text)
        if len(en_lines) < 2:
            continue
        title = f"Lesson {num}"
        m = re.search(rf"Lesson\s*!?\s*{num}\b\s*([^\n]+)", ocr_text, re.I)
        if m:
            rest = _clean(m.group(1))
            rest = re.sub(r"Listen to the tape.*", "", rest, flags=re.I).strip()
            if rest and _is_mostly_en(rest) and len(rest) < 80:
                title = rest
        sentences = [{"id": str(i), "en": s, "cn": ""} for i, s in enumerate(en_lines)]
        _write_lesson(
            api_out,
            1,
            num,
            title=title,
            sentences=sentences,
            source=f"student_pdf_ocr:p{found_page}",
        )
        filled += 1
        print(f"  B1 L{num}: OCR page {found_page} ({len(sentences)} sents)")
    if filled:
        _rewrite_book_index(api_out, 1)
    return filled


def inventory(drop: Path) -> dict:
    files = []
    for path in drop.rglob("*"):
        if path.is_file():
            files.append(
                {
                    "path": str(path.relative_to(drop)),
                    "ext": path.suffix.lower(),
                    "bytes": path.stat().st_size,
                }
            )
    by_ext: dict[str, int] = {}
    for row in files:
        by_ext[row["ext"] or "(none)"] = by_ext.get(row["ext"] or "(none)", 0) + 1
    return {
        "root": str(drop),
        "file_count": len(files),
        "by_ext": by_ext,
        "files": files,
        "has_book3": any("第三册" in f["path"] for f in files),
        "audio_count": sum(
            1 for f in files if f["ext"] in {".mp3", ".m4a", ".wav", ".lrc"}
        ),
    }


def coverage(api_out: Path) -> dict:
    out = {}
    for book, expected in EXPECTED.items():
        miss = _missing(api_out, book)
        out[str(book)] = {
            "expected": expected,
            "with_text": expected - len(miss),
            "missing": miss,
        }
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drop", type=Path, default=Path("docs/教材/新概念"))
    parser.add_argument("--api-out", type=Path, default=Path("services/api/data/curriculum/nce"))
    parser.add_argument("--ocr", action=argparse.BooleanOptionalAction, default=True)
    parser.add_argument("--summary-json", type=Path, default=None)
    args = parser.parse_args()

    inv = inventory(args.drop)
    print("Drop inventory:", inv["by_ext"], "audio=", inv["audio_count"], "book3=", inv["has_book3"])

    # Base extract first
    import importlib.util
    import sys

    extract_path = Path(__file__).resolve().parent / "extract_licensed_drop.py"
    spec = importlib.util.spec_from_file_location("extract_licensed_drop", extract_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load {extract_path}")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["extract_licensed_drop"] = mod
    spec.loader.exec_module(mod)
    mod.extract(args.drop, api_out=args.api_out, stage_out=None)

    b2 = fill_book2(args.drop, args.api_out)
    b1 = fill_book1_ocr(args.drop, args.api_out) if args.ocr else 0
    cov = coverage(args.api_out)
    summary = {
        "inventory": {k: inv[k] for k in ("root", "file_count", "by_ext", "has_book3", "audio_count")},
        "filled": {"book1_ocr": b1, "book2_openings": b2},
        "coverage": cov,
        "audio_plan": "No audio in drop. Keep has_media=false; upload later to OSS media/reading/nce/nce-book{N}/audio/.",
    }
    print("Coverage:", {k: f"{v['with_text']}/{v['expected']}" for k, v in cov.items()})
    if args.summary_json:
        args.summary_json.parent.mkdir(parents=True, exist_ok=True)
        args.summary_json.write_text(
            json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )


if __name__ == "__main__":
    main()
