"""Extract per-question stem/options/context from parsed Cambridge part layouts.

No OCR is performed here: the extractor works on the PDF text layer parsed by
``cambridge_parse``.  Image-only prompts/options keep explicit page references
instead of inventing text.
"""
from __future__ import annotations

import re
from typing import Any

from . import cambridge_parse as cp

MARKER_RES = (
    re.compile(r"\((\d{1,3})\)\.?_{2,}"),
    re.compile(r"\((\d{1,3})\)\.?\.{2,}"),
    re.compile(r"\((\d{1,3})\)\.?"),
    re.compile(r"[xX](\d{1,3})[xX]+"),
)


def _strip_instructions(text: str) -> str:
    return re.sub(r"\s+", " ", text or "").strip()


def _group_rows(lines: list[cp.Line]) -> list[list[cp.Line]]:
    frags = sorted(lines, key=lambda ln: ((ln.bbox[1] + ln.bbox[3]) / 2,
                                         ln.bbox[0]))
    rows: list[list[cp.Line]] = []
    for ln in frags:
        cy = (ln.bbox[1] + ln.bbox[3]) / 2
        if rows:
            prev = rows[-1]
            pcy = sum((x.bbox[1] + x.bbox[3]) / 2 for x in prev) / len(prev)
            if abs(cy - pcy) <= 3.2:
                prev.append(ln)
                continue
        rows.append([ln])
    for group in rows:
        group.sort(key=lambda ln: ln.bbox[0])
    return rows


def _rows_from_lines(lines: list[cp.Line]) -> list[dict[str, Any]]:
    """Cluster line fragments with near-identical y-centres into visual rows."""
    out = []
    for group in _group_rows(lines):
        text = " ".join(ln.text.strip() for ln in group if ln.text.strip())
        text = re.sub(r"\s+", " ", text).strip()
        if text:
            out.append({
                "text": text,
                "bbox": (min(g.bbox[0] for g in group),
                         min(g.bbox[1] for g in group),
                         max(g.bbox[2] for g in group),
                         max(g.bbox[3] for g in group)),
            })
    return out


def _noise(text: str, pg: cp.PageLayout) -> bool:
    t = text.strip()
    if not t:
        return True
    if t.isdigit() and len(t) <= 3:
        return True
    low = t.lower()
    if "turn over" in low or low in {"do not write", "blank page"}:
        return True
    if low.startswith("you now have") or "write your answers on the answer sheet" in low:
        return True
    if t.startswith("©") or "cambridge assessment" in low:
        return True
    return False


def _band_rows(pages: list[cp.PageLayout], layout: cp.PartLayout,
               number: int, *, x_max: float | None = None,
               x_min: float | None = None,
               exclude_pages: set[int] | None = None) -> list[dict[str, Any]]:
    ordered = sorted(layout.locations.values(),
                     key=lambda q: (q.page, q.bbox[1]))
    loc = layout.locations[number]
    nxt = None
    for q in ordered:
        if (q.page, q.bbox[1]) > (loc.page, loc.bbox[1]):
            nxt = q
            break
    lines: list[cp.Line] = []
    for p in layout.pages:
        if p < loc.page or (nxt is not None and p > nxt.page):
            continue
        if exclude_pages and p in exclude_pages:
            continue
        pg = pages[p - 1]
        y_lo = max(45.0, loc.bbox[1] - 30.0) if p == loc.page else 45.0
        y_hi = (nxt.bbox[1] - 2.0
                if (nxt is not None and p == nxt.page)
                else pg.height - 55.0)
        for ln in pg.lines:
            if ln.bbox[1] < y_lo or ln.bbox[1] > y_hi:
                continue
            if x_max is not None and ln.bbox[0] >= x_max:
                continue
            if x_min is not None and ln.bbox[2] <= x_min:
                continue
            if _noise(ln.text, pg):
                continue
            if p == loc.page and abs(ln.bbox[1] - loc.bbox[1]) < 3:
                t = ln.text.strip()
                if t == str(number):
                    continue
                m_num = re.match(r"^(\d{1,3})\s+(.*)$", t)
                if t.startswith(f"{number} ") or (
                        m_num and abs(ln.bbox[1] - loc.bbox[1]) < 6):
                    stripped = (t[len(str(number)):].strip()
                                if t.startswith(f"{number} ") else
                                m_num.group(2).strip())
                    ln = cp.Line(ln.page, ln.bbox, stripped,
                                 tuple((tok[0], *tok[1:]) for tok in ln.tokens
                                       if not (tok[0].strip().isdigit()
                                               and len(tok[0].strip()) <= 3)))
            lines.append(ln)
    return _rows_from_lines(lines)


def _anchor_is_inline(line: cp.Line, loc: cp.QuestionLocation) -> bool:
    if not line.tokens:
        return True
    text = line.text.strip()
    # A normal question anchor starts with a printed question number (OCR may
    # misread that number, e.g. 15 -> 45, but the row is still layout-based).
    if text == str(loc.number) or re.match(r"^\d{1,3}\s+\S", text):
        return False
    return True


def _context_around_marker(pages: list[cp.PageLayout],
                           loc: cp.QuestionLocation) -> str:
    pg = pages[loc.page - 1]
    for ln in pg.lines:
        for pat in MARKER_RES:
            for match in pat.finditer(ln.text):
                if int(match.group(1)) == loc.number:
                    tail = re.sub(r"^\s*[.…_]{2,}", "", ln.text[match.end():])
                    text = ln.text[:match.start()] + " ______ " + tail
                    return re.sub(r"\s+", " ", text).strip()
    return ""


def _parse_options(rows: list[dict[str, Any]], width: int) -> tuple[str, dict]:
    """Split rows into stem text and adjacent option dict."""
    labels = [chr(ord("A") + i) for i in range(max(0, width))]
    option_re = re.compile(r"^([A-Z])(?:[.)_\-])?\s+(.*)$")
    inline_re = re.compile(r"(?:^|\s)([A-Z])(?:[.)_\-])?\s+")
    stem_parts: list[str] = []
    options: dict[str, str] = {}
    current: str | None = None
    for row in rows:
        text = row["text"].strip()
        if labels and text == " ".join(labels):
            # A row containing only option letters marks image options.
            options = {}
            current = None
            continue
        # Several OCR options can share one visual row: "A left B moved C got".
        matched_inline = []
        expect = 0
        for m_in in inline_re.finditer(text):
            if expect < len(labels) and m_in.group(1) == labels[expect]:
                prefix = text[:m_in.start()].strip()
                if not matched_inline and prefix and not prefix.isdigit():
                    break
                matched_inline.append(m_in)
                expect += 1
                if expect >= len(labels):
                    break
        if len(matched_inline) >= 2 and matched_inline[0].group(1) == labels[0]:
            for i, m_in in enumerate(matched_inline):
                end = (matched_inline[i + 1].start()
                       if i + 1 < len(matched_inline) else len(text))
                options[m_in.group(1)] = text[m_in.end():end].strip(" ._")
                current = m_in.group(1)
            continue
        m = option_re.match(text)
        if m and m.group(1) in labels:
            current = m.group(1)
            options[current] = m.group(2).strip()
            continue
        if text in labels and len(text) == 1:
            current = text
            options.setdefault(current, "")
            continue
        if current is not None:
            options[current] = (options[current] + " " + text).strip()
        else:
            stem_parts.append(text)
    # Drop anchor number prefix from stem rows.
    stem = " ".join(stem_parts).strip()
    stem = re.sub(r"^\d{1,3}\s+", "", stem).strip()
    return stem, {k: v for k, v in options.items() if v or k in labels}


def _bare_label(text: str) -> str:
    t = text.strip().rstrip(".")
    if len(t) == 1 and "A" <= t <= "H":
        return t
    return ""


def _label_and_inline_title(text: str, labels: list[str]) -> tuple[str, str]:
    """Return (label, inline_title) for bare labels or OCR "A Title" lines."""
    lab = _bare_label(text)
    if lab:
        return lab, ""
    m = re.match(r"^([A-H])[.)]?\s+(\S.*)$", text.strip())
    if m and m.group(1) in labels:
        return m.group(1), m.group(2).strip()
    return "", ""


def _option_bank(pages: list[cp.PageLayout], span: list[int],
                 width: int,
                 bounds: dict[int, list[float]] | None = None
                 ) -> dict[str, str]:
    """Parse the part-level option bank (matching / shared options).

    Labels are located as bare-letter fragments followed by title text on the
    same row (which excludes stray letters/example answers), then each option
    is collected from its own text column up to the next label in that column.
    If ``bounds`` is supplied it is filled with per-page ``[min_x, max_x]``
    horizontal extents of accepted option-bank text.
    """
    labels = [chr(ord("A") + i) for i in range(max(0, width))]
    if not labels:
        return {}
    info: dict[str, dict[str, Any]] = {}
    for p in span:
        pg = pages[p - 1]
        lines = [ln for ln in pg.lines if not _noise(ln.text, pg)]
        for group in _group_rows(lines):
            for i, ln in enumerate(group):
                lab, inline_title = _label_and_inline_title(ln.text, labels)
                if lab not in labels or lab in info:
                    continue
                title_x = None
                if inline_title:
                    title_x = ln.bbox[0] + 16.0
                else:
                    for other in group[i + 1:]:
                        if _label_and_inline_title(other.text, labels)[0] in labels:
                            continue
                        if other.bbox[0] - ln.bbox[0] <= 90:
                            title_x = other.bbox[0]
                            break
                if title_x is None:
                    continue
                info[lab] = {
                    "page": p, "x": ln.bbox[0], "y": ln.bbox[1],
                    "title_x": title_x, "inline_title": inline_title,
                    "header_x1": ln.bbox[2],
                }
    out: dict[str, str] = {}
    for lab in labels:
        meta = info.get(lab)
        if meta is None:
            continue
        p = meta["page"]
        pg = pages[p - 1]
        next_y = pg.height - 55.0
        for lab2 in labels:
            m2 = info.get(lab2)
            if (lab2 != lab and m2 and m2["page"] == p
                    and abs(m2["x"] - meta["x"]) <= 30
                    and m2["y"] > meta["y"] + 1):
                next_y = min(next_y, m2["y"] - 2.0)
        pieces = []
        if meta.get("inline_title"):
            pieces.append((meta["y"], meta["title_x"], meta["header_x1"],
                           meta["inline_title"]))
        for group in _group_rows([
                ln for ln in pg.lines if not _noise(ln.text, pg)]):
            for ln in group:
                if ln.bbox[1] < meta["y"] - 3 or ln.bbox[1] >= next_y:
                    continue
                if abs(ln.bbox[0] - meta["title_x"]) > 25:
                    continue
                if _bare_label(ln.text):
                    continue
                # The label row itself was already captured as inline_title;
                # do not collect the same row a second time.
                if (abs(ln.bbox[1] - meta["y"]) <= 3
                        and _label_and_inline_title(ln.text, labels)[0] == lab):
                    continue
                pieces.append((ln.bbox[1], ln.bbox[0], ln.bbox[2],
                               ln.text.strip()))
        pieces.sort()
        txt = re.sub(r"\s+", " ", " ".join(t for _, _, _, t in pieces)).strip()
        if txt and bounds is not None:
            cur = bounds.setdefault(p, [1e9, -1e9])
            cur[0] = min(cur[0], meta["x"],
                         *(x0 for _, x0, _, _ in pieces))
            cur[1] = max(cur[1], *(x1 for _, _, x1, _ in pieces))
        if txt:
            out[lab] = txt[:400]
    return out


def _bank_label_positions(pages: list[cp.PageLayout], span: list[int],
                          width: int) -> list[tuple[int, float, float]]:
    """Positions (page, x, y) of accepted option-bank labels."""
    labels = [chr(ord("A") + i) for i in range(max(0, width))]
    found: list[tuple[int, float, float]] = []
    seen: set[str] = set()
    for p in span:
        pg = pages[p - 1]
        lines = [ln for ln in pg.lines if not _noise(ln.text, pg)]
        for group in _group_rows(lines):
            for i, ln in enumerate(group):
                lab, inline_title = _label_and_inline_title(ln.text, labels)
                if lab not in labels or lab in seen:
                    continue
                title_x = None
                if inline_title:
                    title_x = ln.bbox[0] + 16.0
                else:
                    for other in group[i + 1:]:
                        if _label_and_inline_title(other.text, labels)[0] in labels:
                            continue
                        if other.bbox[0] - ln.bbox[0] <= 90:
                            title_x = other.bbox[0]
                            break
                if title_x is None:
                    continue
                seen.add(lab)
                found.append((p, ln.bbox[0], ln.bbox[1]))
    return found


def _question_option_tables(pages: list[cp.PageLayout], span: list[int],
                            width: int) -> dict[int, dict[str, str]]:
    """Parse per-question option rows such as ``19 A class B subject C course``."""
    labels = [chr(ord("A") + i) for i in range(max(0, width))]
    if not labels:
        return {}
    tables: dict[int, dict[str, str]] = {}
    for p in span:
        pg = pages[p - 1]
        # Standalone numbers are row keys here. The generic page-noise
        # filter drops them, merging every choice column into one option.
        lines = [ln for ln in pg.lines
                 if ln.text.strip().isdigit() or not _noise(ln.text, pg)]
        for group in _group_rows(lines):
            if len(group) < len(labels) + 1:
                continue
            first = group[0].text.strip()
            if not first.isdigit():
                continue
            number = int(first)
            # Locate each option letter in x order.
            positions: list[tuple[str, int]] = []
            used: set[str] = set()
            for i, ln in enumerate(group[1:], start=1):
                lab = _bare_label(ln.text)
                if lab in labels and lab not in used:
                    positions.append((lab, i))
                    used.add(lab)
            if [lab for lab, _ in positions] != labels[:len(positions)]:
                continue
            if not positions:
                continue
            opts: dict[str, str] = {}
            for k, (lab, idx) in enumerate(positions):
                x_start = group[idx].bbox[0]
                x_end = (group[positions[k + 1][1]].bbox[0]
                         if k + 1 < len(positions) else 1e9)
                pieces = [ln.text.strip() for j, ln in enumerate(group)
                          if j > idx and group[j].bbox[0] < x_end - 2
                          and group[j].bbox[0] >= x_start - 2]
                opts[lab] = re.sub(r"\s+", " ", " ".join(pieces)).strip()
            if len(opts) == len(labels) and all(opts.values()):
                tables[number] = opts
    return tables


def extract_part(pages: list[cp.PageLayout], layout: cp.PartLayout,
                 *, mode: int, expected_keys: list[str] | int | str,
                 part_instruction: str = "") -> dict[str, Any]:
    """Return a JSON-serialisable extraction result for one Part.

    ``mode`` follows papers.py: -2 speaking, -1 writing, 0 gap-fill, >=3
    choice/matching width.  ``expected_keys`` is the independent paper-definition
    answer list/string used only for shape checks at call sites.
    """
    span = list(layout.pages)
    span_text = "\n".join(pages[p - 1].text for p in span)
    material_pages = [
        {
            "page": p,
            "width": pages[p - 1].width,
            "height": pages[p - 1].height,
            "text": pages[p - 1].text,
        }
        for p in span
    ]
    result: dict[str, Any] = {
        "part": layout.part,
        "pages": span,
        "mode": mode,
        "choices": layout.choices,
        "word_limit": layout.word_limit,
        "heading_minutes": layout.heading_minutes,
        "heading": layout.heading,
        "materials": material_pages,
        "questions": [],
        "subjective": None,
    }
    if mode < 0:
        raw = span_text
        # Strip repeated page headers/footers and the Part heading line.
        lines = []
        for p in span:
            pg = pages[p - 1]
            for ln in pg.lines:
                if _noise(ln.text, pg):
                    continue
                if ln.bbox[1] < 48 or ln.bbox[3] > pg.height - 55:
                    continue
                lines.append(ln.text.strip())
        prompt = _strip_instructions(" ".join(lines))
        if layout.heading and prompt.startswith(layout.heading):
            prompt = prompt[len(layout.heading):].strip()
        result["subjective"] = {
            "kind": "writing" if mode == -1 else "speaking",
            "requirement": prompt[:4000],
            "word_limit": layout.word_limit,
            "minutes": layout.heading_minutes,
            "prompt_pages": span,
            "prompt_text": prompt[:12000],
        }
        return result

    width = layout.choices or (mode if mode >= 3 else 0)
    tables = (_question_option_tables(pages, span, width)
              if width > 0 else {})
    need_bank = mode == 8 or (mode >= 3 and any(
        _anchor_is_inline(_line_for_loc(pages, loc), loc)
        for loc in layout.locations.values()))
    bank_bounds: dict[int, list[float]] = {}
    bank = (_option_bank(pages, span, width, bounds=bank_bounds)
            if need_bank else {})

    for number in layout.question_numbers:
        loc = layout.locations.get(number)
        if loc is None:
            result["questions"].append({
                "number": number, "missing_anchor": True,
                "stem": "", "options": {}, "page": None, "bbox": None,
                "stem_kind": "missing",
            })
            continue
        anchor_line = _line_for_loc(pages, loc)
        inline = _anchor_is_inline(anchor_line, loc)
        stem = ""
        options: dict[str, str] = {}
        stem_kind = "text"
        if inline or mode == 0:
            stem = _context_around_marker(pages, loc)
            if not stem:
                stem = _strip_instructions(anchor_line.text)
                if stem.startswith(f"{number} "):
                    stem = stem[len(str(number)):].strip()
            if mode == 8:
                options = dict(bank)
            elif mode >= 3:
                options = dict(tables.get(number) or bank)
        else:
            x_max = None
            x_min = None
            if mode == 8 and loc.page in bank_bounds:
                bx0, bx1 = bank_bounds[loc.page]
                if loc.bbox[2] < bx0:
                    x_max = bx0 - 8
                elif loc.bbox[0] > bx1:
                    x_min = bx1 + 8
            rows = _band_rows(
                pages, layout, number, x_max=x_max, x_min=x_min,
                exclude_pages={bp for bp in bank_bounds if bp > loc.page}
                if mode == 8 else None)
            # Remove the anchor row text itself from the stem.
            if rows:
                anchor_y = loc.bbox[1]
                rows = [r for r in rows if not (
                    r["bbox"][1] <= anchor_y + 2 and
                    r["bbox"][3] >= anchor_y - 2 and
                    r["text"].strip() == str(number))]
                if (rows and rows[0]["text"].startswith(f"{number} ") and
                        abs(rows[0]["bbox"][1] - anchor_y) < 6):
                    rows[0] = dict(rows[0],
                                   text=rows[0]["text"][len(str(number)):].strip())
            if mode >= 3:
                stem, options = _parse_options(rows, width)
                if mode == 8 and not options:
                    options = dict(bank)
                if not options and tables.get(number):
                    options = dict(tables[number])
            else:
                stem = " ".join(r["text"] for r in rows).strip()
        if not stem:
            if mode >= 3:
                stem_kind = "image_reference"
                stem = f"[图片/版面试题，见第{loc.page}页]"
            else:
                stem_kind = "empty"
        if mode >= 3 and width:
            labels = [chr(ord("A") + i) for i in range(width)]
            missing = [l for l in labels
                       if l not in options or not str(options[l]).strip()]
            # Fill any missing/unparsed option with an explicit page reference
            # rather than inventing option text.
            for l in missing:
                options[l] = f"[图片选项，见第{loc.page}页]"
            options = {l: options[l] for l in labels}
        result["questions"].append({
            "number": number,
            "stem": stem,
            "stem_kind": stem_kind,
            "options": options,
            "options_kind": "text" if any(
                v and not v.startswith("[图片") for v in options.values())
            else ("image_reference" if options else "none"),
            "page": loc.page,
            "bbox": list(loc.bbox),
            "inline_anchor": bool(inline),
        })
    return result


def _line_for_loc(pages: list[cp.PageLayout],
                  loc: cp.QuestionLocation) -> cp.Line:
    pg = pages[loc.page - 1]
    cy = (loc.bbox[1] + loc.bbox[3]) / 2
    best = None
    best_d = 1e9
    for ln in pg.lines:
        # Match the line fragment containing the anchor bbox.
        if (ln.bbox[0] - 2 <= loc.bbox[2] and ln.bbox[2] + 2 >= loc.bbox[0]
                and ln.bbox[1] - 3 <= cy <= ln.bbox[3] + 3):
            d = abs((ln.bbox[1] + ln.bbox[3]) / 2 - cy)
            if d < best_d:
                best, best_d = ln, d
    if best is not None:
        return best
    return cp.Line(loc.page, tuple(loc.bbox), str(loc.number),
                   ((str(loc.number), *loc.bbox),))
