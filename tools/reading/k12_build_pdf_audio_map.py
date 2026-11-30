"""Build page_to_seq maps for PEP textbooks (mirrors apps mobile k12_pdf_audio_sync)."""

from __future__ import annotations

import json
import re
import urllib.request
from pathlib import Path

API = "https://acquireenglish.curlhairai.com/api/reading/textbooks"
OUT = Path(r"D:\AcquireEnglish\tmp\k12_page_maps")
OUT.mkdir(parents=True, exist_ok=True)


def http_json(url: str) -> dict:
    with urllib.request.urlopen(url, timeout=90) as resp:
        return json.loads(resp.read().decode("utf-8"))


def norm(raw: str) -> str:
    s = raw.lower().replace("’", "'").replace("‘", "'")
    s = re.sub(r"[\u2000-\u200b\ufeff]", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def parse_unit_printed(contents: str) -> dict[int, int]:
    text = re.sub(r"[\u2000-\u200b]", " ", contents)
    out: dict[int, int] = {}
    for pattern in (
        r"Unit\s+(\d+)\s+[A-Za-z][A-Za-z \-]*?\s+(\d+)\b",
        r"Unit\s+(\d+)\s+[A-Za-z][A-Za-z \-]*?\s*\n\s*(\d+)\b",
    ):
        for m in re.finditer(pattern, text, flags=re.I):
            out.setdefault(int(m.group(1)), int(m.group(2)))
    return out


def parse_revision(contents: str) -> int | None:
    text = re.sub(r"[\u2000-\u200b]", " ", contents)
    m = re.search(r"Revision\s+[A-Za-z][A-Za-z \-]*?\s+(\d+)\b", text, flags=re.I)
    if m:
        return int(m.group(1))
    m = re.search(r"Revision\s+[A-Za-z][A-Za-z \-]*?\s*\n\s*(\d+)\b", text, flags=re.I)
    return int(m.group(1)) if m else None


def infer_offset(page_texts: list[str], unit_printed: dict[int, int]) -> int:
    u1 = unit_printed.get(1)
    if u1 is None:
        return 5
    for i, t in enumerate(page_texts):
        if "Contents" in t or "目录" in t:
            continue
        if not re.search(r"Unit\s+1\b", t, flags=re.I):
            continue
        if i < 3:
            continue
        return (i + 1) - u1
    return 5


def activity_phrase(lesson: dict) -> str:
    src = norm(lesson.get("source_name") or f"{lesson.get('audio_key')}.mp3")
    m = re.search(r"unit\s+\d+(?:\s+[abc])?\s+(.+)\.mp3$", src)
    if m:
        return norm(m.group(1))
    return norm(str(lesson.get("title") or ""))


def markers_for(lesson: dict) -> list[str]:
    phrase = activity_phrase(lesson)
    marks = {phrase, norm(str(lesson.get("title") or ""))}
    if "circle" in phrase:
        marks.update({"letters and sounds", "can you read the words"})
    if "project" in phrase:
        marks.add("project")
    if "start to read" in phrase:
        marks.add("start to read")
    if "let's talk" in phrase or "lets talk" in phrase:
        marks.add("let's talk")
    if "listen and do" in phrase:
        marks.add("listen and do")
    return [m for m in marks if len(m) >= 4]


def proportional(lessons: list[dict], page_count: int) -> dict[str, dict[str, int]]:
    if not lessons or page_count <= 0:
        return {"page_to_seq": {}, "seq_to_start_page": {}}
    ordered = sorted(lessons, key=lambda x: int(x.get("seq") or 0))
    start = 7 if page_count > 12 else 1
    usable = max(1, page_count - start + 1)
    seq_to_start: dict[int, int] = {}
    for i, lesson in enumerate(ordered):
        page = start + (i * usable) // len(ordered)
        page = min(max(page, 1), page_count)
        seq_to_start[int(lesson["seq"])] = page
    page_to_seq: dict[int, int] = {}
    for p in range(1, page_count + 1):
        best_seq = None
        best_start = -1
        for seq, sp in seq_to_start.items():
            if sp <= p and sp >= best_start:
                best_start = sp
                best_seq = seq
        if best_seq is not None:
            page_to_seq[p] = best_seq
    return {
        "page_to_seq": {str(k): v for k, v in page_to_seq.items()},
        "seq_to_start_page": {str(k): v for k, v in seq_to_start.items()},
    }


def build_map(lessons: list[dict], page_texts: list[str]) -> dict:
    if not lessons or not page_texts:
        return proportional(lessons, len(page_texts))
    contents = ""
    for i, t in enumerate(page_texts[:12]):
        if ("Contents" in t or "目录" in t) and re.search(r"Unit\s+1", t, flags=re.I):
            contents = t
            break
    if not contents:
        contents = page_texts[4] if len(page_texts) > 4 else page_texts[0]
    unit_printed = parse_unit_printed(contents)
    if not unit_printed:
        return proportional(lessons, len(page_texts))
    rev = parse_revision(contents)
    offset = infer_offset(page_texts, unit_printed)
    page_count = len(page_texts)

    def pdf_of(printed: int) -> int:
        return min(max(printed + offset, 1), page_count + 1)

    units = sorted(unit_printed)
    ranges: dict[int, tuple[int, int]] = {}
    for i, u in enumerate(units):
        start = pdf_of(unit_printed[u])
        end = (
            pdf_of(unit_printed[units[i + 1]])
            if i + 1 < len(units)
            else pdf_of(rev or (unit_printed[u] + 12))
        )
        ranges[u] = (start, min(max(end, start + 1), page_count + 1))

    by_seq = {int(l["seq"]): l for l in lessons}
    seq_to_start: dict[int, int] = {}
    for unit, (start, end) in ranges.items():
        unit_lessons = [l for l in lessons if int(l.get("unit") or 0) == unit]
        cursor = start
        for idx, lesson in enumerate(unit_lessons):
            marks = markers_for(lesson)
            best = None
            best_score = 0
            mid = (start + end) // 2
            sec = str(lesson.get("section") or "").upper()
            for p in range(cursor, end):
                if p > page_count:
                    break
                nt = norm(page_texts[p - 1])
                score = 0
                for k in marks:
                    if k in nt:
                        score += 12 + len(k)
                if sec == "A" and p < mid:
                    score += 4
                if sec == "B" and p >= mid - 2:
                    score += 4
                if sec == "C" and p >= mid:
                    score += 4
                if score > best_score:
                    best_score = score
                    best = p
                if score >= 24:
                    break
            assigned = best if best is not None else min(max(cursor, start), end - 1)
            assigned = min(max(assigned, 1), page_count)
            seq_to_start[int(lesson["seq"])] = assigned
            next_stay = False
            if idx + 1 < len(unit_lessons):
                nxt = activity_phrase(unit_lessons[idx + 1])
                if nxt and nxt in norm(page_texts[assigned - 1]):
                    next_stay = True
            cursor = assigned if next_stay else assigned + 1

    page_to_seq: dict[int, int] = {}
    for p in range(1, page_count + 1):
        unit = None
        for u, (start, end) in ranges.items():
            if start <= p < end:
                unit = u
                break
        if unit is None:
            continue
        pool = [
            (seq, sp)
            for seq, sp in seq_to_start.items()
            if by_seq.get(seq, {}).get("unit") == unit and sp <= p
        ]
        if not pool:
            first = None
            for lesson in lessons:
                if int(lesson.get("unit") or 0) != unit:
                    continue
                if first is None or int(lesson["seq"]) < int(first["seq"]):
                    first = lesson
            if first is not None:
                page_to_seq[p] = int(first["seq"])
            continue
        pool.sort(key=lambda x: (x[1], x[0]))
        on_page = [x for x in pool if x[1] == p]
        page_to_seq[p] = (on_page[0] if on_page else pool[-1])[0]

    if not page_to_seq:
        return proportional(lessons, page_count)
    return {
        "page_to_seq": {str(k): v for k, v in page_to_seq.items()},
        "seq_to_start_page": {str(k): v for k, v in seq_to_start.items()},
        "offset": offset,
        "unit_printed": unit_printed,
    }


def extract_texts(pdf_path: Path) -> list[str]:
    from pypdf import PdfReader

    reader = PdfReader(str(pdf_path))
    return [(page.extract_text() or "") for page in reader.pages]


def main() -> None:
    catalog = http_json(API)
    books = catalog.get("books") or []
    print("books", len(books))
    for row in books:
        book_id = str(row.get("book_id") or "").strip()
        if not book_id:
            continue
        print("==", book_id)
        detail = http_json(f"{API}/{book_id}")
        pdf_url = detail.get("pdf_url")
        lessons = detail.get("lessons") or []
        if not pdf_url:
            print("  no pdf_url")
            continue
        pdf_path = OUT / f"{book_id}.pdf"
        if not pdf_path.is_file() or pdf_path.stat().st_size < 10000:
            print("  download pdf...")
            urllib.request.urlretrieve(pdf_url, pdf_path)
        texts = extract_texts(pdf_path)
        sync = build_map(lessons, texts)
        payload = {
            "book_id": book_id,
            "page_count": len(texts),
            "lesson_count": len(lessons),
            **sync,
        }
        out = OUT / f"{book_id}.page_map.json"
        out.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        mapped = len(sync.get("page_to_seq") or {})
        print(f"  pages={len(texts)} mapped={mapped} -> {out.name}")


if __name__ == "__main__":
    main()
