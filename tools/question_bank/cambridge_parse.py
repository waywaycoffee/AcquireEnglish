"""Deterministic parser for Cambridge KET / PET / FCE papers.

The parser works on a *layout* representation of each page (PDF text layer or
PaddleOCR-VL blocks, see ``ocr_backend.py``) so the same logic applies to
electronic PDFs and scanned copies.  Electronic PDFs keep their text layer and
can be cross-checked against OCR results; the text layer is never discarded.

Scope: locate each Part's page span, question numbers, question anchors,
printed option letters, word limits, speaking timings and the book answer key
(including accepted variants).  Nothing here writes to the question bank.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

LETTERS = "ABCDEFGH"

# "Reading and Use of English ● Part 1", "Listening \uf09f Part 2",
# "Reading and Use of English y Part 5" (FCE4 uses a stray glyph word).
HEADING_RE = re.compile(
    r"^\s*(?:(?:Reading and Use of English|Writing|Listening)"
    r"\s*(?:[^\w\s]+|[a-zA-Z](?=\s))\s*)?"
    r"Parts?\s+(\d+(?:\s*(?:and|&|,)\s*\d+)*)\b", re.I)


def _normalize_text(text: str) -> str:
    """Decode PDFs that store Latin glyphs in the Private Use Area.

    Some FCE sample PDFs encode every character as U+F020..U+F07E (ASCII
    shifted by 0xF000).  Mapping that range back to ASCII keeps the text layer
    usable without OCR.
    """
    if not text:
        return text
    out = []
    special = {
        0xF085: ".", 0xF091: '"', 0xF092: "'", 0xF093: "\u201c",
        0xF094: "\u201d", 0xF096: "\u2013", 0xF097: "\u2014",
    }
    for ch in text:
        code = ord(ch)
        if 0xF020 <= code <= 0xF07E:
            out.append(chr(code - 0xF000))
        elif code in special:
            out.append(special[code])
        else:
            out.append(ch)
    return "".join(out)

QRANGE_RE = re.compile(r"Questions?\s+(\d+)\s*[–\-—]\s*(\d+)", re.I)
QSINGLE_RE = re.compile(r"\bQuestion\s+(\d+)\b")

WORD_LIMIT_RE = re.compile(r"(\d+)(?:\s*[–\-—]\s*(\d+))?\s+words\b", re.I)


# ---------------------------------------------------------------------------
# Layout model
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class Line:
    page: int
    bbox: tuple[float, float, float, float]
    text: str
    # (token, x0, y0, x1, y1)
    tokens: tuple[tuple[str, float, float, float, float], ...] = ()


@dataclass
class Block:
    page: int
    bbox: tuple[float, float, float, float]
    text: str
    order: int = 0


@dataclass
class PageLayout:
    page: int
    width: float
    height: float
    text: str
    blocks: list[Block] = field(default_factory=list)
    lines: list[Line] = field(default_factory=list)
    source: str = "text"
    has_content: bool = True


@dataclass(frozen=True)
class QuestionLocation:
    number: int
    page: int
    bbox: tuple[float, float, float, float]


@dataclass
class PartLayout:
    part: int
    pages: list[int]
    question_numbers: list[int]
    locations: dict[int, QuestionLocation] = field(default_factory=dict)
    choices: int = 0
    word_limit: dict | None = None
    heading_minutes: list[int] | None = None
    heading: str = ""


# ---------------------------------------------------------------------------
# Loading pages
# ---------------------------------------------------------------------------
def _lines_from_words(words, page_no: int = 0) -> list[Line]:
    """Group PyMuPDF words by (block, line) into reading-order lines."""
    grouped: dict[tuple[int, int], list] = {}
    for w in words:
        x0, y0, x1, y1, text, block_no, line_no = w[:7]
        grouped.setdefault((block_no, line_no), []).append(
            (text, float(x0), float(y0), float(x1), float(y1)))
    lines = []
    for key in sorted(grouped, key=lambda k: (min(t[2] for t in grouped[k]),
                                               min(t[1] for t in grouped[k]))):
        toks = sorted(grouped[key], key=lambda t: t[1])
        text = " ".join(t[0] for t in toks).strip()
        if not text:
            continue
        lines.append(Line(
            page=page_no,
            bbox=(min(t[1] for t in toks), min(t[2] for t in toks),
                  max(t[3] for t in toks), max(t[4] for t in toks)),
            text=text,
            tokens=tuple(toks),
        ))
    return lines


def _split_rotated_line(line: Line) -> Line:
    """Rebuild word tokens for rotated pages where PyMuPDF returns one word.

    On 90/270-degree pages PyMuPDF's word extractor treats a whole visual line
    as a single token (because the baseline runs vertically).  Splitting the
    decoded line and distributing the x extent keeps anchors/options usable.
    """
    if len(line.tokens) != 1 or " " not in line.text:
        return line
    parts = line.text.split()
    if len(parts) < 2:
        return line
    total = sum(len(p) for p in parts) + len(parts) - 1
    x0, y0, x1, y1 = line.bbox
    usable = max(1.0, x1 - x0)
    unit = usable / total
    cur = x0
    toks = []
    for part in parts:
        w = max(0.5, unit * len(part))
        toks.append((part, cur, y0, cur + w, y1))
        cur += w + unit
    return Line(line.page, line.bbox, line.text,
                tuple(toks))


def load_pdf_pages(pdf_path: Path | str, *, ocr_engine=None,
                   min_chars: int = 40) -> list[PageLayout]:
    """Read a PDF into page layouts (text layer first, OCR only if empty).

    ``ocr_engine`` must provide ``recognize_pdf_page`` (see
    ``PaddleOCRVLEngine``); it is only called for pages whose text layer is
    shorter than ``min_chars``.
    """
    try:
        import pymupdf
    except Exception as exc:  # pragma: no cover - dependency missing
        raise RuntimeError("pymupdf is required to read PDFs") from exc
    pages: list[PageLayout] = []
    with pymupdf.open(str(pdf_path)) as doc:
        for i, page in enumerate(doc, start=1):
            raw_text = page.get_text()
            text = _normalize_text(raw_text)
            width, height = float(page.rect.width), float(page.rect.height)
            if len(text.strip()) < min_chars and ocr_engine is not None:
                pages.append(_ocr_page(ocr_engine, pdf_path, i, width, height))
                continue
            rot = page.rotation_matrix if page.rotation else None
            blocks = []
            for raw in page.get_text("blocks"):
                x0, y0, x1, y1, btxt = raw[:5]
                rect = (float(x0), float(y0), float(x1), float(y1))
                if rot is not None:
                    r = pymupdf.Rect(rect) * rot
                    rect = (float(r.x0), float(r.y0), float(r.x1),
                            float(r.y1))
                blocks.append(Block(i, rect,
                                    _normalize_text(str(btxt)).strip()))
            words = page.get_text("words")
            if rot is not None:
                # FCE2 sample PDFs have rotated pages; word boxes come back
                # in unrotated page space.
                fixed = []
                for w in words:
                    r = pymupdf.Rect(w[:4]) * rot
                    fixed.append((float(r.x0), float(r.y0), float(r.x1),
                                  float(r.y1), str(w[4]), *w[5:]))
                words = fixed
            if text != raw_text:
                # PUA glyphs are decoded per word so token anchors stay in
                # sync with the decoded page text.
                words = [(*w[:4], _normalize_text(str(w[4])), *w[5:])
                         for w in words]
            lines = _lines_from_words(words, i)
            if rot is not None:
                lines = [_split_rotated_line(ln) for ln in lines]
            blocks.sort(key=lambda b: (b.bbox[1], b.bbox[0]))
            for order, b in enumerate(blocks):
                b.order = order
            has_content = bool(blocks) or bool(page.get_images())
            pages.append(PageLayout(i, width, height, text, blocks, lines,
                                    source="text", has_content=has_content))
    return pages


def _ocr_page(ocr_engine, pdf_path, page_no, width, height) -> PageLayout:
    from . import ocr_backend

    result = ocr_engine.recognize_pdf_page(pdf_path, page_no)
    data = ocr_backend.result_to_page_layout(
        result, page_no=page_no, page_width_pt=width,
        page_height_pt=height)
    blocks = [Block(page_no, tuple(b["bbox"]), b["text"], i)
              for i, b in enumerate(data["blocks"])]
    lines: list[Line] = []
    for b in blocks:
        for piece in str(b.text).splitlines():
            piece = piece.strip()
            if not piece:
                continue
            toks = tuple(
                (tok, b.bbox[0], b.bbox[1], b.bbox[2], b.bbox[3])
                for tok in piece.split())
            lines.append(Line(page_no, b.bbox, piece, toks))
    lines.sort(key=lambda ln: (ln.bbox[1], ln.bbox[0]))
    return PageLayout(page_no, width, height, data["text"], blocks, lines,
                      source="paddleocr-vl", has_content=bool(blocks))


def _page_informative(text: str) -> bool:
    """False for BLANK PAGE / Turn over pages with only a page number."""
    t = re.sub(r"BLANK\s*PAGE", "", text, flags=re.I)
    t = re.sub(r"Turn\s*over\s*[^\w\s]?", "", t, flags=re.I)
    t = re.sub(r"[^A-Za-z0-9]", "", t)
    return len(t) > 2


# ---------------------------------------------------------------------------
# Part spans
# ---------------------------------------------------------------------------
def _heading_numbers(text: str) -> list[tuple[list[int], str]]:
    """Return every Part heading on a page as (part numbers, heading line)."""
    if "Contents" in text[:500]:
        return []
    found: list[tuple[list[int], str]] = []
    seen: set[int] = set()
    for raw in text.splitlines():
        line = raw.strip()
        if not line or len(line) > 90:
            continue
        m = HEADING_RE.match(line)
        if not m:
            continue
        nums = [int(x) for x in re.findall(r"\d+", m.group(1))]
        fresh = [n for n in nums if n not in seen]
        if fresh:
            seen.update(fresh)
            found.append((fresh, line))
    return found


def part_headings(pages: list[PageLayout]) -> list[tuple[int, list[int], str]]:
    hits = []
    for pg in pages:
        for nums, line in _heading_numbers(pg.text):
            hits.append((pg.page, nums, line))
    return hits


def part_spans(pages: list[PageLayout]) -> dict[int, list[int]]:
    """Map each part number (first occurrence) to its page span."""
    hits = part_headings(pages)
    spans: dict[int, list[int]] = {}
    total = len(pages)
    for idx, (page_no, nums, _line) in enumerate(hits):
        new = [n for n in nums if n not in spans]
        if not new:
            continue
        # find the next heading on a later page that starts a different group
        end = total
        for j in range(idx + 1, len(hits)):
            nxt_page, nxt_nums, _ = hits[j]
            if nxt_page > page_no and not set(nxt_nums) & set(nums):
                end = nxt_page - 1
                break
        end = max(end, page_no)
        while end > page_no and not _page_informative(pages[end - 1].text):
            end -= 1
        for n in new:
            spans[n] = list(range(page_no, end + 1))
    return spans


def part_heading_line(pages: list[PageLayout], span: list[int],
                      part: int) -> str:
    for p in span:
        for nums, line in _heading_numbers(pages[p - 1].text):
            if part in nums:
                return line
    return ""


# ---------------------------------------------------------------------------
# Questions, anchors, options
# ---------------------------------------------------------------------------
def question_numbers(pages: list[PageLayout], span: list[int]) -> list[int]:
    """Exam question numbers printed in the part (empty for writing/speaking)."""
    text = "\n".join(pages[p - 1].text for p in span)
    m = QRANGE_RE.search(text)
    if m:
        start, end = int(m.group(1)), int(m.group(2))
        if 0 < start <= end <= 200:
            return list(range(start, end + 1))
    m = QSINGLE_RE.search(text)
    if m:
        return [int(m.group(1))]
    # Gap ranges without the word "questions", e.g. FCE Part 6
    # "each gap (37 – 42)."
    m = re.search(r"\((\d{1,3})\s*[–\-—]\s*(\d{1,3})\)", text)
    if m:
        start, end = int(m.group(1)), int(m.group(2))
        if 0 < start <= end <= 200:
            return list(range(start, end + 1))
    return []


def _is_number_token(tok: str, number: int) -> bool:
    tok = tok.strip()
    return tok in (str(number), f"({number})", f"{number}.", f"{number})",
                   f"({number}).")


def _anchor_number(line: Line, wanted: set[int]) -> int | None:
    """Return the question number this line anchors, if any."""
    text = line.text.strip()
    if not text or not line.tokens:
        return None
    low = text.lower()
    if (re.search(r"\bquestions?\b", low) or re.search(r"\bpart\s+\d", low)
            or "answer sheet" in low):
        return None
    first = line.tokens[0][0].strip()
    for n in wanted:
        if _is_number_token(first, n) or text == str(n):
            return n
    for tok in line.tokens:
        t = tok[0].strip()
        # parenthesised gap numbers may sit mid-line: "went to (25) ...."
        if t in {f"({n})" for n in wanted} or t in {f"({n})." for n in wanted}:
            return int(t.strip("()."))
        # FCE Part 6 embeds gap markers as x37xxxx / X40xxxx
        m = re.fullmatch(r"[xX](\d{1,3})[xX]+", t)
        if m and int(m.group(1)) in wanted:
            return int(m.group(1))
    return None


def _is_page_number(line: Line, pg: PageLayout) -> bool:
    text = line.text.strip()
    if not text.isdigit():
        return False
    cx = (line.bbox[0] + line.bbox[2]) / 2
    if abs(cx - pg.width / 2) >= pg.width * 0.15:
        return False
    return line.bbox[1] < pg.height * 0.12 or line.bbox[3] > pg.height - 55


def locate_questions(pages: list[PageLayout], span: list[int],
                     numbers: list[int]) -> dict[int, QuestionLocation]:
    """Find the first body occurrence of each question's printed number."""
    found: dict[int, QuestionLocation] = {}
    wanted = set(numbers)
    for p in span:
        if not wanted:
            break
        pg = pages[p - 1]
        bottom = pg.height - 55.0
        for line in pg.lines:
            if line.bbox[3] > bottom or not line.tokens:
                continue
            if _is_page_number(line, pg):
                continue
            low = line.text.lower()
            if (re.search(r"\bquestions?\b", low)
                    or re.search(r"\bpart\s+\d", low)
                    or "answer sheet" in low):
                continue
            toks = line.tokens
            for i, tok in enumerate(toks):
                t = tok[0].strip()
                cand: int | None = None
                if t.isdigit() and len(t) <= 3:
                    n = int(t)
                    at_start = (i == 0)
                    next_tok = (toks[i + 1][0].strip()
                                if i + 1 < len(toks) else "")
                    is_range = (at_start and next_tok in {"-", "–", "—", "−"}
                                and i + 2 < len(toks)
                                and toks[i + 2][0].strip().rstrip(",").isdigit())
                    next_is_x = (
                        i + 1 < len(toks)
                        and re.fullmatch(r"[xX]+", toks[i + 1][0].strip())
                        is not None)
                    if n in wanted and ((at_start and not is_range) or next_is_x):
                        cand = n
                else:
                    mp = re.fullmatch(r"\((\d{1,3})\)\.?", t)
                    mx = re.fullmatch(r"[xX](\d{1,3})[xX]+", t)
                    if mp:
                        n = int(mp.group(1))
                        if n in wanted:
                            cand = n
                    elif mx:
                        n = int(mx.group(1))
                        if n in wanted:
                            cand = n
                if cand is not None and cand in wanted:
                    found[cand] = QuestionLocation(
                        cand, p,
                        (float(tok[1]), float(tok[2]), float(tok[3]),
                         float(tok[4])))
                    wanted.discard(cand)
    return found


def question_regions(pages: list[PageLayout], span: list[int],
                     locations: dict[int, QuestionLocation]) -> dict[int, tuple]:
    """Vertical band from a question anchor up to the next anchor."""
    ordered = sorted(locations.values(), key=lambda q: (q.page, q.bbox[1]))
    regions: dict[int, tuple] = {}
    for i, q in enumerate(ordered):
        pg = pages[q.page - 1]
        y0 = q.bbox[1]
        nxt = ordered[i + 1] if i + 1 < len(ordered) else None
        if nxt is not None and nxt.page == q.page:
            y1 = max(y0 + 1.0, nxt.bbox[1] - 2.0)
        else:
            y1 = float(pg.height) - 55.0
        regions[q.number] = (0.0, y0, float(pg.width), y1)
    return regions


def _option_count_in_band(pg: PageLayout, y0: float, y1: float) -> int:
    labels: set[str] = set()
    for line in pg.lines:
        ly = line.bbox[1]
        if ly < y0 - 2 or ly > y1:
            continue
        for tok in line.tokens:
            t = tok[0].strip()
            if len(t) == 1 and t in LETTERS:
                labels.add(t)
    count = 0
    for letter in LETTERS:
        if letter in labels:
            count += 1
        else:
            break
    return count


def _part_level_option_labels(pages: list[PageLayout],
                              span: list[int]) -> int:
    labels: set[str] = set()
    for p in span:
        for line in pages[p - 1].lines:
            text = line.text.strip()
            if not text or len(text) > 120:
                continue
            m = re.match(r"^([A-H])(?:\s|$)", text)
            if m:
                # single-letter label or "A Adam – Nature Camp"
                labels.add(m.group(1))
    count = 0
    for letter in LETTERS:
        if letter in labels:
            count += 1
        else:
            break
    return count


def _instruction_choice_width(pages: list[PageLayout],
                              span: list[int]) -> int:
    text = re.sub(r"\s+", " ", " ".join(pages[p - 1].text for p in span))
    m = re.search(r"\bA\s*[–\-—]\s*([A-H])\b", text)
    if m:
        return ord(m.group(1)) - ord("A") + 1
    return 0


def detect_choices(pages: list[PageLayout], span: list[int],
                   locations: dict[int, QuestionLocation]) -> int:
    """Printed option width (A..N) detected from the paper.

    Choice parts repeat the option letters in each question band; matching and
    gapped-text parts list the option bank once, so fall back to part-level
    option labels and finally to the instruction's ``(A – G)`` range.
    Cambridge choice parts always print at least three options, so smaller
    counts are treated as zero (stray uppercase letters inside passages).
    """
    if locations:
        regions = question_regions(pages, span, locations)
        counts: dict[int, int] = {}
        for number, region in regions.items():
            q = locations[number]
            pg = pages[q.page - 1]
            n = _option_count_in_band(pg, region[1], region[3])
            counts[n] = counts.get(n, 0) + 1
        if counts:
            best = max(counts, key=lambda k: (counts[k], k))
            if best >= 3:
                return best
    labels = _part_level_option_labels(pages, span)
    if labels >= 3:
        return labels
    instruction = _instruction_choice_width(pages, span)
    if instruction >= 3:
        return instruction
    return 0


# ---------------------------------------------------------------------------
# Word limits / timings
# ---------------------------------------------------------------------------
def parse_word_limit(pages: list[PageLayout], span: list[int]) -> dict | None:
    text = "\n".join(pages[p - 1].text for p in span)
    for raw in text.splitlines():
        low = raw.lower()
        if "word" not in low or ("write" not in low and "answer" not in low):
            continue
        m = WORD_LIMIT_RE.search(low)
        if m:
            return {
                "min": int(m.group(1)),
                "max": int(m.group(2)) if m.group(2) else None,
                "text": re.sub(r"\s+", " ", raw).strip(),
            }
    flat = re.sub(r"\s+", " ", text)
    m = re.search(r"write\b[^.]{0,120}?(\d+)(?:\s*[–\-—]\s*(\d+))?\s+words",
                  flat, re.I)
    if m:
        return {
            "min": int(m.group(1)),
            "max": int(m.group(2)) if m.group(2) else None,
            "text": m.group(0).strip(),
        }
    return None


def parse_heading_minutes(heading: str,
                          page_text: str | None = None) -> list[int] | None:
    """Minutes printed next to a speaking Part heading, e.g. ``(3-4 minutes)``.

    Some papers put the timing on the line below the heading ("Part 1" /
    "2 minutes (3 minutes for groups of three)"), so fall back to the first
    timing line on the opening page.
    """
    if heading and re.search(r"\d+\s*[–\-—]?\s*(?:\d+\s*)?(?:minutes|mins)",
                             heading, re.I):
        m = re.search(r"(\d+)\s*[–\-—]\s*(\d+)\s*(?:minutes|mins)",
                      heading, re.I)
        if m:
            return [int(m.group(1)), int(m.group(2))]
        m = re.search(r"(\d+)\s*(?:minutes|mins)", heading, re.I)
        if m:
            return [int(m.group(1))]
    if page_text:
        for raw in page_text.splitlines():
            line = raw.strip()
            m = re.match(r"^\(?(\d+)\s*[–\-—]\s*(\d+)\s*(?:minutes|mins)",
                         line, re.I)
            if m:
                return [int(m.group(1)), int(m.group(2))]
            m = re.match(r"^\(?(\d+)\s*(?:minutes|mins)", line, re.I)
            if m:
                return [int(m.group(1))]
    return None


# ---------------------------------------------------------------------------
# Full part parse
# ---------------------------------------------------------------------------
def parse_part(pages: list[PageLayout], part: int, *,
               subjective: bool = False) -> PartLayout:
    spans = part_spans(pages)
    if part not in spans:
        raise ValueError(f"part {part} heading not found")
    span = spans[part]
    if subjective:
        numbers: list[int] = []
        locations: dict[int, QuestionLocation] = {}
        choices = 0
    else:
        numbers = question_numbers(pages, span)
        locations = locate_questions(pages, span, numbers)
        choices = detect_choices(pages, span, locations)
    heading = part_heading_line(pages, span, part)
    minutes = parse_heading_minutes(heading, pages[span[0] - 1].text)
    return PartLayout(
        part=part,
        pages=span,
        question_numbers=numbers,
        locations=locations,
        choices=choices,
        word_limit=parse_word_limit(pages, span),
        heading_minutes=minutes,
        heading=heading,
    )


# ---------------------------------------------------------------------------
# Answer key
# ---------------------------------------------------------------------------
def _page_matches_section(text: str, section: str) -> bool:
    flat = re.sub(r"\s+", " ", text)
    if section == "reading":
        return bool(re.search(r"READING AND USE OF ENGLISH\s*\|\s*ANSWER KEY",
                              flat, re.I))
    if section == "listening":
        return bool(re.search(r"LISTENING\s*\|\s*ANSWER KEY", flat, re.I))
    return True


def parse_answer_keys(pages: list[PageLayout], *,
                      section: str | None = None) -> dict[int, dict[int, str]]:
    """Parse ``{part: {number: raw_answer}}`` from answer-key pages.

    Question numbers are recognised only when they continue the previous
    number (``prev + 1``); otherwise a bare integer line is answer content
    (e.g. KET listening Part 2 answers ``19`` and ``65``).  Multi-line answers
    (FCE Part 4 and bracketed Part 2 alternatives) are joined with `` | ``.
    """
    chunks: list[tuple[int, int, list[str]]] = []
    current_part: int | None = None
    current_num: int | None = None
    prev_num: int | None = None
    for pg in pages:
        if section and not _page_matches_section(pg.text, section):
            continue
        # Key PDFs repeat a header table on every page and each page starts a
        # fresh Part table, so a Part never leaks across a page boundary.
        current_part = None
        current_num = None
        prev_num = None
        for raw in pg.text.splitlines():
            line = raw.strip()
            if not line:
                continue
            if re.match(r"In Part \d+,", line, re.I):
                continue
            if re.fullmatch(r"(?:READING AND USE OF ENGLISH|LISTENING)\s*\|.*", line, re.I):
                current_part = None
                current_num = None
                continue
            mp = re.fullmatch(r"PART\s+(\d+)", line, re.I)
            if mp:
                current_part = int(mp.group(1))
                current_num = None
                prev_num = None
                continue
            if current_part is None:
                continue
            if line.upper() in ("KEY", "Q"):
                continue
            if re.fullmatch(r"\d{1,3}", line):
                n = int(line)
                if current_num is None or n == prev_num + 1:
                    current_num = n
                    prev_num = n
                    chunks.append((current_part, n, []))
                    continue
                # numeric answer content falls through
            if current_num is not None:
                chunks[-1][2].append(line)
    result: dict[int, dict[int, str]] = {}
    for part, num, lines in chunks:
        answer = re.sub(r"\s+", " ", " | ".join(lines)).strip()
        result.setdefault(part, {})[num] = answer
    return result


def _strip_optional(text: str) -> str:
    out = text
    while True:
        nxt = re.sub(r"\([^()]*\)", "", out)
        if nxt == out:
            break
        out = nxt
    return re.sub(r"\s+", " ", out).strip(" -")


def _add_variant(out: list[str], value: str) -> None:
    value = re.sub(r"\s+", " ", value).strip()
    if value and value not in out:
        out.append(value)


def answer_variants(raw: str) -> list[str]:
    """Accepted answer variants from a raw key cell.

    ``/``, ``|`` and ``OR`` separate alternatives; bracketed words are
    optional (so both the omitted and the included form are accepted, e.g.
    ``(a) cow`` -> ``a cow`` / ``cow``; ``(the) (dark) gardens`` ->
    ``the dark gardens`` / ``gardens``); ``(rather than ...)`` and
    ``(not ...)`` examiner notes are discarded.
    """
    if not raw:
        return []
    text = re.sub(r"\s+", " ", raw).strip()
    text = re.sub(r"\((?:rather than|not)\b[^()]*(?:\([^()]*\)[^()]*)*\)",
                  " ", text, flags=re.I)
    pieces = re.split(r"\s*\|\s*|\s+OR\s+|\s*/\s*", text)
    out: list[str] = []
    for piece in pieces:
        piece = piece.strip().strip(".").strip()
        if not piece:
            continue
        _add_variant(out, piece)
        bare = _strip_optional(piece)
        if bare and bare != piece:
            _add_variant(out, bare)
        expanded = re.sub(r"[()]", "", piece)
        expanded = re.sub(r"\s+", " ", expanded).strip()
        # Nested parentheses mix optional phrases and optional words in
        # ambiguous ways ("(with (lurking) cats)"); only the raw and the
        # fully-omitted forms are kept for those.
        if (expanded and expanded != piece
                and not re.search(r"\([^()]*\(", piece)):
            for option in re.split(r"\s*/\s*", expanded):
                _add_variant(out, option)
    return out


def answer_signature(raw: str) -> list[str]:
    """Order-independent comparison key for accepted answer variants."""
    return sorted({re.sub(r"[^a-z0-9]", "", v.lower())
                   for v in answer_variants(raw) if v.strip()})


# ---------------------------------------------------------------------------
# Listening transcripts
# ---------------------------------------------------------------------------
_WORD_NUMBERS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                 "six": 6}


def parse_transcript_end_pages(pages: list[PageLayout]) -> dict[int, int]:
    """Map Part number to the page holding "That is the end of Part N"."""
    ends: dict[int, int] = {}
    for pg in pages:
        for m in re.finditer(r"end of Part\s+([A-Za-z0-9]+)", pg.text, re.I):
            tok = m.group(1).lower()
            n = int(tok) if tok.isdigit() else _WORD_NUMBERS.get(tok)
            if n and n not in ends:
                ends[n] = pg.page
    return ends


# ---------------------------------------------------------------------------
# Listening audio mapping
# ---------------------------------------------------------------------------
def audio_files_for_part(audio_files: list[str], part_count: int,
                         part: int) -> list[str]:
    """Audio files that belong to one listening Part of a paper."""
    files = sorted(audio_files)
    if not files:
        return []
    if len(files) == 1:
        # single whole-test recording: shared by every Part
        return files
    if len(files) == part_count:
        return [files[part - 1]]
    if len(files) == 11 and part_count == 4:
        # FCE sample paper 1: 8 files for Part 1 questions + 1 per other Part
        buckets = [files[:8], [files[8]], [files[9]], [files[10]]]
        return buckets[part - 1]
    return []


def audio_plan(audio_files: list[str], part_count: int, part: int,
               question_numbers: list[int]) -> list[dict]:
    """Per-question audio assignment ``[{number, file}]`` for a Part."""
    files = audio_files_for_part(audio_files, part_count, part)
    if not files:
        return []
    if len(files) == len(question_numbers) and len(files) > 1:
        return [{"number": n, "file": f}
                for n, f in zip(question_numbers, files)]
    # whole-part (or whole-test) recording: every question uses the same file
    return [{"number": n, "file": files[0] if len(files) == 1 else files}
            for n in question_numbers]
