#!/usr/bin/env python3
"""Extract authorized NCE Books 1–4 lesson packs from a local licensed drop.

Reads PDF/DOCX under e.g. ``docs/教材/新概念`` (user-asserted authorization).
Writes schema-A JSON under ``services/api/data/curriculum/nce/lessons/`` and a
staging tree for ``validate_drop.py``.

No network, no pirate mirrors. Audio is not packaged (OSS later).
"""

from __future__ import annotations

import argparse
import json
import re
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable

EXPECTED = {1: 144, 2: 96, 3: 60, 4: 48}

_LESSON_HEAD = re.compile(
    r"^\*?Lesson\s+(\d+)\b(?:\s*[.\-]?\s*)?(.*)$",
    re.IGNORECASE,
)
_FIRST_LISTEN = re.compile(
    r"^First listen and then answer",
    re.IGNORECASE,
)
_STOP_EN = re.compile(
    r"^(New words and expressions|Notes on the text|参考译文|"
    r"Summary writing|Key structures|Exercises|Multiple choice|"
    r"Written exercise|Composition|Letter writing|Special difficulties|"
    r"Can you do this test|PRE-UNIT|Unit\s+\d+\s*:\s*Instructions|"
    r"Appendix)",
    re.IGNORECASE,
)
_CN_ONLY_STOP = re.compile(
    r"^(Summary writing|Key structures|Exercises|Multiple choice|"
    r"Written exercise|Composition|Letter writing|Special difficulties|"
    r"New words|Notes on the text|Can you do this test|Appendix|"
    r"Lesson\s+\d+)",
    re.IGNORECASE,
)
_TITLE_SPLIT = re.compile(
    r"^(.+?)([\u4e00-\u9fff].*)$",
)
_SENT_SPLIT = re.compile(
    r"(?<=[.!?…])\s+(?=[\"'“‘A-Z])|(?<=[。！？])\s*",
)


@dataclass
class LessonPack:
    book: int
    lesson: int
    title: str = ""
    title_zh: str = ""
    sentences: list[dict[str, str]] = field(default_factory=list)
    source: str = ""

    @property
    def ok(self) -> bool:
        return any(str(s.get("en") or "").strip() for s in self.sentences)


def _clean(text: str) -> str:
    text = unicodedata.normalize("NFKC", text or "")
    text = text.replace("\u00a0", " ").replace("\t", " ")
    text = re.sub(r"[ \u3000]+", " ", text)
    return text.strip()


def _is_cjk(text: str) -> bool:
    return any("\u4e00" <= c <= "\u9fff" for c in text)


def _is_mostly_en(text: str) -> bool:
    letters = sum(c.isalpha() for c in text)
    cjk = sum(1 for c in text if "\u4e00" <= c <= "\u9fff")
    if letters < 2:
        return False
    return cjk * 2 < letters


def _split_title(rest: str) -> tuple[str, str]:
    rest = _clean(rest)
    rest = re.sub(r"\s+\d+\s*$", "", rest)
    if not rest:
        return "", ""
    m = _TITLE_SPLIT.match(rest)
    if m:
        return _clean(m.group(1)), _clean(m.group(2))
    if _is_cjk(rest) and not _is_mostly_en(rest):
        return "", rest
    return rest, ""


def _split_sentences(text: str) -> list[str]:
    text = _clean(text)
    if not text:
        return []
    # Keep dialogue lines intact when already short.
    if "\n" in text:
        parts = [_clean(p) for p in text.splitlines() if _clean(p)]
        if len(parts) > 1:
            return parts
    chunks = [_clean(p) for p in _SENT_SPLIT.split(text) if _clean(p)]
    return chunks or [text]


def _pair_sentences(en_lines: list[str], cn_lines: list[str]) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    n = max(len(en_lines), len(cn_lines))
    if not en_lines and cn_lines:
        # Schema requires en — keep Chinese in cn and leave a placeholder en
        # only when we truly have no English (should be rare after filters).
        return []
    for i in range(len(en_lines)):
        en = en_lines[i]
        cn = cn_lines[i] if i < len(cn_lines) else ""
        if not en:
            continue
        out.append({"id": str(len(out)), "en": en, "cn": cn})
    # If CN is a single paragraph for many EN sentences, attach to first only
    # (already handled by index pairing). Extra CN dropped intentionally.
    del n
    return out


def _iter_docx_paragraphs(path: Path) -> list[str]:
    from docx import Document

    doc = Document(str(path))
    return [_clean(p.text) for p in doc.paragraphs]


def _parse_book1_student(docx: Path) -> dict[int, LessonPack]:
    paras = _iter_docx_paragraphs(docx)
    packs: dict[int, LessonPack] = {}
    # Titles from early TOC-ish lines + tables later filled.
    for i, raw in enumerate(paras):
        m = _LESSON_HEAD.match(raw)
        if not m:
            continue
        num = int(m.group(1))
        # Skip pure TOC rows that end with a page number and appear early.
        if i < 100 and re.search(r"\d+\s*$", raw) and "\t" in (raw + " "):
            title_en, title_zh = _split_title(m.group(2))
            packs.setdefault(
                num,
                LessonPack(book=1, lesson=num, title=title_en, title_zh=title_zh),
            )
            if title_en and not packs[num].title:
                packs[num].title = title_en
            if title_zh and not packs[num].title_zh:
                packs[num].title_zh = title_zh
            continue
        if i < 50:
            continue
        title_en, title_zh = _split_title(m.group(2))
        en_buf: list[str] = []
        cn_buf: list[str] = []
        mode = "seek"
        for j in range(i + 1, len(paras)):
            line = paras[j]
            if not line:
                continue
            if _LESSON_HEAD.match(line):
                break
            if re.match(r"^参考译文", line):
                mode = "cn"
                continue
            if mode == "cn":
                if _CN_ONLY_STOP.match(line):
                    break
                if _is_cjk(line):
                    cn_buf.extend(_split_sentences(line))
                continue
            if _STOP_EN.match(line):
                mode = "after"
                continue
            if mode == "after":
                continue
            # Skip listen prompts / OCR junk / vocab phonetic dumps
            if re.match(
                r"^(Listen to the tape|听录音|fisa\b|H听)",
                line,
                re.I,
            ):
                continue
            if line.count("/") >= 2 and re.search(r"/[^\s]{0,12}/", line):
                continue
            if _is_mostly_en(line):
                # Strip speaker labels like "MR. BLAKE :"
                cleaned = re.sub(
                    r"^[A-Z][A-Z0-9 .\-]{1,20}:\s*",
                    "",
                    line,
                )
                cleaned = _clean(cleaned)
                if cleaned and not re.match(r"^(Listen to the tape)", cleaned, re.I):
                    en_buf.append(cleaned)
        sentences = _pair_sentences(en_buf, cn_buf)
        pack = packs.get(num) or LessonPack(book=1, lesson=num)
        if title_en:
            pack.title = title_en
        if title_zh:
            pack.title_zh = title_zh
        if not pack.title and title_en:
            pack.title = title_en
        if sentences:
            pack.sentences = sentences
            pack.source = "student_docx"
        packs[num] = pack

    # TOC table titles
    try:
        from docx import Document

        doc = Document(str(docx))
        for table in doc.tables:
            for row in table.rows:
                cells = [_clean(c.text.replace("\n", " ")) for c in row.cells]
                if not cells:
                    continue
                m = re.match(r"^Lesson\s+(\d+)\s*$", cells[0], re.I)
                if not m or len(cells) < 2:
                    continue
                num = int(m.group(1))
                te, tz = _split_title(cells[1])
                pack = packs.setdefault(num, LessonPack(book=1, lesson=num))
                if te and not pack.title:
                    pack.title = te
                if tz and not pack.title_zh:
                    pack.title_zh = tz
    except Exception:  # noqa: BLE001
        pass
    return packs


def _parse_book2_student(docx: Path) -> dict[int, LessonPack]:
    paras = _iter_docx_paragraphs(docx)
    packs: dict[int, LessonPack] = {}

    # Pass 1: explicit Lesson N headers after TOC.
    for i, raw in enumerate(paras):
        if i < 200:
            # harvest TOC titles
            m = _LESSON_HEAD.match(raw)
            if m:
                num = int(m.group(1))
                te, tz = _split_title(m.group(2))
                pack = packs.setdefault(num, LessonPack(book=2, lesson=num))
                if te:
                    pack.title = te
                if tz:
                    pack.title_zh = tz
            continue
        m = _LESSON_HEAD.match(raw)
        if not m:
            continue
        num = int(m.group(1))
        te, tz = _split_title(m.group(2))
        en_paras: list[str] = []
        cn_paras: list[str] = []
        mode = "seek"
        for j in range(i + 1, len(paras)):
            line = paras[j]
            if not line:
                continue
            if _LESSON_HEAD.match(line) and j > i:
                break
            if _FIRST_LISTEN.match(line) or re.match(r"^听录音", line):
                continue
            if re.match(r"^参考译文", line):
                mode = "cn"
                continue
            if mode == "cn":
                if _CN_ONLY_STOP.match(line):
                    break
                if _is_cjk(line):
                    cn_paras.append(line)
                continue
            if _STOP_EN.match(line):
                mode = "after"
                continue
            if mode == "after":
                continue
            # Question line after listen prompt — skip short interrogatives before body
            if mode == "seek" and line.endswith("?") and len(line) < 120:
                # could be comprehension Q; next English para is body
                continue
            if _is_mostly_en(line) and len(line) > 40:
                mode = "en"
                en_paras.append(line)
            elif mode == "en" and _is_mostly_en(line):
                en_paras.append(line)
        en_lines: list[str] = []
        for para in en_paras:
            en_lines.extend(_split_sentences(para))
        cn_lines: list[str] = []
        for para in cn_paras:
            cn_lines.extend(_split_sentences(para))
        sentences = _pair_sentences(en_lines, cn_lines)
        pack = packs.get(num) or LessonPack(book=2, lesson=num)
        if te:
            pack.title = te
        if tz:
            pack.title_zh = tz
        if sentences:
            pack.sentences = sentences
            pack.source = "student_docx"
        packs[num] = pack

    # Pass 2: recover lessons whose "Lesson N" header was OCR-lost but
    # "First listen…" + English body remain. Lesson number may appear
    # *after* the 参考译文 as "Unit N Lesson M".
    unit_lesson = re.compile(
        r"(?:Unit\s+\d+\s+)?Lesson\s+(\d+)\b",
        re.IGNORECASE,
    )

    def _guess_lesson_num(start: int, end: int) -> int | None:
        for back in range(start - 1, max(200, start - 30), -1):
            m = _LESSON_HEAD.match(paras[back])
            if m:
                return int(m.group(1))
            um = unit_lesson.search(paras[back])
            if um:
                return int(um.group(1))
        for fwd in range(end, min(len(paras), end + 80)):
            line = paras[fwd]
            if _FIRST_LISTEN.match(line):
                break
            um = unit_lesson.search(line)
            if um and (
                line.lower().startswith("unit")
                or _is_cjk(line)
                or _LESSON_HEAD.match(line)
            ):
                return int(um.group(1))
        return None

    def _fill_blank_restore(text: str) -> str:
        # "how long it  \t(last)." → drop blank marker; keep surrounding words.
        text = re.sub(r"\s*\([^)]{1,40}\)", "", text)
        return _clean(re.sub(r"\s{2,}", " ", text))

    i = 200
    while i < len(paras):
        line = paras[i]
        if not _FIRST_LISTEN.match(line):
            i += 1
            continue
        en_paras: list[str] = []
        cn_paras: list[str] = []
        mode = "seek"
        j = i + 1
        while j < len(paras):
            cur = paras[j]
            if not cur:
                j += 1
                continue
            if _FIRST_LISTEN.match(cur):
                break
            if _LESSON_HEAD.match(cur) and en_paras and mode in {"after_en", "cn"}:
                break
            if re.match(r"^参考译文", cur):
                mode = "cn"
                j += 1
                continue
            if mode == "cn":
                if re.match(r"^(Summary writing|Key structures|Exercises|Multiple)", cur, re.I):
                    break
                if cur.lower().startswith("unit ") and "lesson" in cur.lower():
                    # mashed CN continuation sometimes prefixed with Unit N Lesson M
                    cn_part = unit_lesson.sub("", cur, count=1).strip()
                    if _is_cjk(cn_part):
                        cn_paras.append(cn_part)
                    j += 1
                    continue
                if _is_cjk(cur):
                    cn_paras.append(cur)
                j += 1
                continue
            if _STOP_EN.match(cur):
                if "参考译文" in cur:
                    mode = "cn"
                else:
                    mode = "after_en"
                j += 1
                continue
            if mode == "after_en":
                j += 1
                continue
            if re.match(r"^听录音", cur):
                j += 1
                continue
            if mode == "seek" and cur.endswith("?") and len(cur) < 140:
                j += 1
                continue
            if _is_mostly_en(cur) and len(cur) > 40:
                mode = "en"
                en_paras.append(cur)
            elif mode == "en" and _is_mostly_en(cur) and len(cur) > 20:
                en_paras.append(cur)
            j += 1

        num = _guess_lesson_num(i, j)
        if num and en_paras:
            pack = packs.get(num) or LessonPack(book=2, lesson=num)
            if not pack.ok:
                en_lines: list[str] = []
                for para in en_paras:
                    restored = _fill_blank_restore(para)
                    en_lines.extend(_split_sentences(restored))
                cn_lines: list[str] = []
                for para in cn_paras:
                    cn_lines.extend(_split_sentences(para))
                pack.sentences = _pair_sentences(en_lines, cn_lines)
                if pack.ok:
                    pack.source = "student_docx_recovered"
                    packs[num] = pack
        i = j if j > i else i + 1

    # Pass 3: reconstruct EN from fill-blank exercises when still missing.
    for num in range(1, 97):
        pack = packs.get(num)
        if pack and pack.ok:
            continue
        needle = re.compile(rf"Lesson\s+{num}\b", re.I)
        for i, raw in enumerate(paras):
            if i < 200 or not needle.search(raw):
                continue
            # Prefer nearby fill-blank exercise paragraphs with length.
            en_paras = []
            for j in range(i, min(len(paras), i + 40)):
                cur = paras[j]
                if re.search(r"\([^)]{1,20}\)", cur) and _is_mostly_en(cur) and len(cur) > 60:
                    en_paras.append(_fill_blank_restore(cur))
                if len(en_paras) >= 3:
                    break
            if not en_paras:
                continue
            en_lines = []
            for para in en_paras:
                en_lines.extend(_split_sentences(para))
            pack = pack or LessonPack(book=2, lesson=num)
            pack.sentences = _pair_sentences(en_lines, [])
            if pack.ok:
                pack.source = "student_docx_exercise"
                packs[num] = pack
            break
    return packs


def _parse_book4_pdf(pdf: Path) -> dict[int, LessonPack]:
    import pymupdf

    doc = pymupdf.open(str(pdf))
    packs: dict[int, LessonPack] = {}
    # One lesson per page after cover is the common layout of this drop.
    for page_index in range(doc.page_count):
        text = doc[page_index].get_text("text")
        text = text.replace("\r", "")
        # Drop watermark lines
        lines = []
        for raw in text.splitlines():
            line = _clean(raw)
            if not line:
                continue
            if "liuxiaohua" in line.lower() or "声明：" in line:
                continue
            if re.fullmatch(r"\d+", line):
                continue
            lines.append(line)
        joined = "\n".join(lines)
        m = re.search(
            r"\*?Lesson\s+(\d+)\s*(.*)",
            joined,
            re.IGNORECASE,
        )
        if not m:
            continue
        num = int(m.group(1))
        if num < 1 or num > 48:
            continue
        rest = _clean(m.group(2))
        # Title is usually the remainder of the Lesson line or the next EN line.
        title = ""
        body_start = None
        head_re = re.compile(rf"^\*?Lesson\s+{num}\b(.*)$", re.I)
        for idx, line in enumerate(lines):
            hm = head_re.match(line)
            if not hm:
                continue
            te, _tz = _split_title(hm.group(1))
            title = te
            body_start = idx + 1
            break
        if body_start is None:
            continue
        if not title and body_start < len(lines) and _is_mostly_en(lines[body_start]):
            # Title on its own line
            maybe = lines[body_start]
            if len(maybe) < 80 and not maybe.endswith("."):
                title = maybe
                body_start += 1
        body_lines = []
        for line in lines[body_start:]:
            if re.match(r"^\*?Lesson\s+\d+", line, re.I):
                break
            if not _is_mostly_en(line):
                continue
            body_lines.append(line)
        body = " ".join(body_lines)
        en_lines = _split_sentences(body)
        # Prefer finer split on periods for long pages
        if len(en_lines) <= 2 and body:
            en_lines = [
                _clean(s)
                for s in re.split(r"(?<=[.!?])\s+", body)
                if _clean(s)
            ]
        sentences = [{"id": str(i), "en": s, "cn": ""} for i, s in enumerate(en_lines) if s]
        packs[num] = LessonPack(
            book=4,
            lesson=num,
            title=title or rest or f"Lesson {num}",
            title_zh="",
            sentences=sentences,
            source="book4_pdf",
        )
    return packs


def _write_pack(out_lessons: Path, pack: LessonPack) -> None:
    out_lessons.mkdir(parents=True, exist_ok=True)
    payload = {
        "schemaVersion": 1,
        "book": pack.book,
        "lesson": pack.lesson,
        "title": pack.title or f"Lesson {pack.lesson}",
        "titleZh": pack.title_zh or "",
        "mode": "segments",
        "langMode": "bi" if any(s.get("cn") for s in pack.sentences) else "en",
        "sentences": pack.sentences,
        "source": pack.source,
    }
    path = out_lessons / f"{pack.lesson:03d}.json"
    path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def _write_book_index(
    book_dir: Path,
    book: int,
    packs: dict[int, LessonPack],
    *,
    expected: int,
) -> dict:
    lessons = []
    for num in range(1, expected + 1):
        pack = packs.get(num)
        lessons.append(
            {
                "seq": num,
                "lesson": num,
                "unit": ((num - 1) // {1: 12, 2: 8, 3: 6, 4: 6}[book]) + 1,
                "title": (pack.title if pack else "") or f"Lesson {num}",
                "title_zh": (pack.title_zh if pack else "") or "",
                "has_text": bool(pack and pack.ok),
                "sentence_count": len(pack.sentences) if pack else 0,
                "lesson_rel": f"lessons/{num:03d}.json" if pack and pack.ok else None,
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
    book_dir.mkdir(parents=True, exist_ok=True)
    (book_dir / "book.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return index


def extract(
    drop_root: Path,
    *,
    api_out: Path,
    stage_out: Path | None,
) -> dict:
    drop_root = drop_root.resolve()
    summary: dict = {"drop_root": str(drop_root), "books": {}}

    # Discover sources
    b1_docx = None
    b2_docx = None
    b4_pdf = None
    for path in drop_root.rglob("*"):
        name = path.name
        if not path.is_file():
            continue
        lower = name.lower()
        if "第一册学生" in name and lower.endswith(".docx"):
            b1_docx = path
        elif "第二册学生" in name and lower.endswith(".docx"):
            b2_docx = path
        elif name == "新概念4.pdf" or (
            "新概念" in name and "4" in name and lower.endswith(".pdf") and path.stat().st_size < 2_000_000
        ):
            b4_pdf = path

    extractors = {
        1: ("docx", b1_docx, _parse_book1_student if b1_docx else None),
        2: ("docx", b2_docx, _parse_book2_student if b2_docx else None),
        3: ("missing", None, None),
        4: ("pdf", b4_pdf, _parse_book4_pdf if b4_pdf else None),
    }

    for book, expected in EXPECTED.items():
        kind, src, fn = extractors[book]
        packs: dict[int, LessonPack] = {}
        if fn and src and src.is_file():
            packs = fn(src)
        book_api = api_out / f"book{book}"
        lessons_dir = book_api / "lessons"
        # clear previous lesson json for this book
        if lessons_dir.is_dir():
            for old in lessons_dir.glob("*.json"):
                old.unlink()
        written = 0
        for num, pack in sorted(packs.items()):
            if not pack.ok:
                continue
            if num < 1 or num > expected:
                continue
            _write_pack(lessons_dir, pack)
            written += 1
            if stage_out is not None:
                stage_lessons = stage_out / f"book{book}" / "lessons"
                _write_pack(stage_lessons, pack)
        index = _write_book_index(book_api, book, packs, expected=expected)
        if stage_out is not None:
            _write_book_index(stage_out / f"book{book}", book, packs, expected=expected)
        summary["books"][str(book)] = {
            "source_kind": kind,
            "source_path": str(src) if src else None,
            "expected": expected,
            "with_text": written,
            "titles_known": sum(1 for p in packs.values() if p.title),
        }
        print(
            f"Book {book}: {written}/{expected} lessons with text "
            f"(source={kind}: {src.name if src else '—'})"
        )
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--drop",
        type=Path,
        default=Path("docs/教材/新概念"),
        help="Licensed drop folder (PDF/DOCX)",
    )
    parser.add_argument(
        "--api-out",
        type=Path,
        default=Path("services/api/data/curriculum/nce"),
        help="API curriculum root (writes bookN/lessons + book.json)",
    )
    parser.add_argument(
        "--stage-out",
        type=Path,
        default=Path("docs/教材/新概念英语"),
        help="Staging root for validate_drop.py (optional empty to skip)",
    )
    parser.add_argument(
        "--summary-json",
        type=Path,
        default=None,
        help="Optional path to write extract summary JSON",
    )
    args = parser.parse_args()
    stage = args.stage_out
    if stage and str(stage).strip() in {"", "-", "none"}:
        stage = None
    summary = extract(args.drop, api_out=args.api_out, stage_out=stage)
    if args.summary_json:
        args.summary_json.parent.mkdir(parents=True, exist_ok=True)
        args.summary_json.write_text(
            json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    missing = [
        int(b)
        for b, row in summary["books"].items()
        if row["with_text"] == 0
    ]
    if missing:
        print(f"NOTE: no lesson text for books {missing}")


if __name__ == "__main__":
    main()
