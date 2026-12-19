"""OCR-cache extraction helper for scanned Cambridge school sets.

The cache is a review aid, never an authority: the caller must verify the
source hash (``scan_cache.load_review_pages``), keep the original PDF page and
boxes, and compare answers against the independently stored paper definitions.
Questions that need OCR recovery or reference placeholders are returned with
explicit ``flag`` entries so the caller can send them to review.
"""
from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Any

from . import cambridge_parse as cp
from . import extractor
from .scan_cache import load_review_pages

ANCHOR_NOISE = re.compile(
    r"^(?:test\s+\d+|reading|writing|listening|speaking|part\s*\d+|"
    r"questions?\s+\d+|p\.?\s*\d+|©|do not write|turn over)", re.I)


@dataclass
class RoleView:
    pages: list[cp.PageLayout]       # local pages renumbered 1..N
    physical: list[int]              # local page -> original PDF page
    slice_start: int                 # 1-based original PDF page of local 1
    source_pdf: str


def role_view(full_pages: list[cp.PageLayout], code: str, level: str,
              role: str, source_pdf: str) -> RoleView:
    if level == "ket":
        if role == "reading":
            start = 2 if code == "ket5" else 1
            length = 10
        elif role == "listening":
            start, length = 1, 6
        elif role == "speaking":
            start, length = 1, 1
        else:
            raise ValueError(f"unexpected KET role {role}")
    elif level == "pet":
        start, length = {
            "reading": (1, 10), "writing": (11, 2),
            "listening": (13, 6), "speaking": (19, 4 if code == "pet7" else 2),
        }[role]
    else:
        raise ValueError(f"scanned branch supports KET/PET only: {code}")
    if start - 1 + length > len(full_pages):
        raise ValueError(f"{code} {source_pdf}: missing pages "
                         f"{start}-{start + length - 1} of {len(full_pages)}")
    local: list[cp.PageLayout] = []
    physical: list[int] = []
    for local_no, phys_no in enumerate(range(start, start + length), 1):
        pg = full_pages[phys_no - 1]
        local.append(cp.PageLayout(
            local_no, pg.width, pg.height, pg.text, pg.blocks, pg.lines,
            source="ocr-cache", has_content=pg.has_content))
        physical.append(phys_no)
    return RoleView(local, physical, start, source_pdf)


def part_local_pages(code: str, level: str, role: str, spec_page: Any,
                     view: RoleView) -> list[int]:
    """Mirror tools.cambridge.papers.build page offsets for scanned school sets."""
    from tools.cambridge import papers as pm
    if spec_page in ("", None) or spec_page == []:
        return list(range(1, len(view.pages) + 1))
    raw = pm.pages(spec_page)
    out: list[int] = []
    for item in raw:
        if not isinstance(item, int):
            continue
        n = item
        if level == "ket" and role != "speaking" and not (
                code == "ket5" and role == "reading"):
            n -= 1
        if level == "pet":
            n += {"reading": -1, "writing": 9,
                  "listening": 11, "speaking": 0}[role]
        local = n - view.slice_start + 1
        if local < 1 or local > len(view.pages):
            raise ValueError(
                f"{code} {role}: page {n} outside slice "
                f"{view.slice_start}..{view.slice_start + len(view.pages) - 1}")
        if local not in out:
            out.append(local)
    return sorted(out)


def expected_number_table(specs: list[Any]) -> list[list[int]]:
    table: list[list[int]] = []
    counter = 1
    for _, mode, expected in specs:
        if mode < 0:
            table.append([])
            continue
        count = len(expected)
        table.append(list(range(counter, counter + count)))
        counter += count
    return table


def _clean_token(text: str) -> str:
    return text.strip().strip("()[]{}.,;:”’\"'")


def _anchor_token_matches(number: int, token: str) -> bool:
    """Match OCR digits where a leading 1 can be misread as 4.

    Observed in KET Reading Part 3: expected 14/15/16 were OCR-read as
    44/45/46 because the tens digit was lost/confused. Keep this narrow to
    the observed two-digit teens shape.
    """
    if token == str(number):
        return True
    if 10 <= number <= 19 and token == "4" + str(number)[1:]:
        return True
    if number in (6, 8) and token in ("6", "8"):
        return True
    return False


def _line_sort_key(page: cp.PageLayout, line: cp.Line):
    return (line.bbox[1], line.bbox[0])


def _part_lines(pages: list[cp.PageLayout], span: list[int]):
    items = []
    for p in span:
        pg = pages[p - 1]
        for ln in pg.lines:
            txt = re.sub(r"\s+", " ", ln.text).strip()
            if not txt or "turn over" in txt.lower():
                continue
            if ln.bbox[1] < 42 or ln.bbox[1] > pg.height - 58:
                continue
            if ln.bbox[1] > pg.height - 58 and re.fullmatch(r"\d{1,3}", txt):
                continue
            if ANCHOR_NOISE.match(txt) and not re.match(r"^\d", txt):
                continue
            items.append((p, ln, txt))
    items.sort(key=lambda x: (x[0], x[1].bbox[1], x[1].bbox[0]))
    return items


def _anchor_time_like(text: str) -> bool:
    """Reject notice/chat codes whose leading digits look like a question number."""
    return bool(re.search(r"\b\d{1,2}:\d{2}\b", text))


def _is_anchor_line(ln: cp.Line, txt: str, number: int) -> tuple[bool, bool]:
    """Return (match, at_start) for a printed question number in this line."""
    if _anchor_time_like(txt):
        return False, False
    raw_tokens = [t[0] for t in ln.tokens] if getattr(ln, "tokens", ()) else []
    toks = []
    for raw in raw_tokens:
        toks.extend(str(raw).split())
    if not toks:
        toks = txt.split()
    if re.match(rf"^\(?{number}\)?(?:[.)]|\s|$)", txt):
        return True, True
    for i, tok in enumerate(toks):
        if _anchor_token_matches(number, _clean_token(tok)):
            # a bare integer or a line-leading number is a reliable anchor
            at_start = (i == 0) or (len(toks) <= 2)
            if at_start:
                return True, True
            return True, False
    return False, False


def _anchor_lines(pages, span, numbers):
    items = _part_lines(pages, span)
    if not items:
        return items, {}, {}
    found: dict[int, int] = {}
    cursor = 0
    for number in numbers:
        exact = None
        loose = None
        for idx in range(cursor, len(items)):
            _p, ln, txt = items[idx]
            ok, at_start = _is_anchor_line(ln, txt, number)
            if not ok:
                continue
            if at_start:
                exact = idx
                break
            if loose is None and len(txt) <= 8:
                loose = idx
        pick = exact if exact is not None else loose
        if pick is not None:
            found[number] = pick
            cursor = pick + 1
    # Fill missing anchors at interpolated real OCR lines, marking recovery.
    recovered: dict[int, int] = {}
    result = dict(found)
    i = 0
    while i < len(numbers):
        if numbers[i] in result:
            i += 1
            continue
        j = i
        while j < len(numbers) and numbers[j] not in result:
            j += 1
        block = numbers[i:j]
        prev_idx = result[numbers[i - 1]] if i > 0 and numbers[i - 1] in result else -1
        next_idx = result[numbers[j]] if j < len(numbers) else len(items)
        for k, number in enumerate(block):
            frac = (k + 1) / (len(block) + 1)
            lo = max(0, prev_idx + 1)
            hi = min(len(items) - 1, next_idx - 1)
            if hi < lo:
                pick = max(0, min(len(items) - 1, prev_idx if prev_idx >= 0 else 0))
            else:
                pick = lo + int(round((hi - lo) * frac))
                pick = max(lo, min(hi, pick))
            while pick in result.values() and pick < hi:
                pick += 1
            result[number] = pick
            recovered[number] = pick
        i = j
    return items, result, recovered


def _heading(pages, span, idx):
    for p in span:
        for ln in pages[p - 1].lines:
            if re.search(rf"\bpart\s*{idx}\b", ln.text, re.I):
                return re.sub(r"\s+", " ", ln.text).strip()[:120]
    return f"Part {idx}"


def _word_limit(pages, span):
    text = " ".join(pages[p - 1].text for p in span)
    m = re.search(r"(\d+)\s*(?:[–\-—]\s*(\d+))?\s*words?\b", text, re.I)
    if not m:
        return None
    lo = int(m.group(1))
    hi = int(m.group(2)) if m.group(2) else None
    return {"min": lo, "max": hi, "text": m.group(0)}


def _fallbacks_for_options(q, mode, width, physical_page):
    opts = dict(q.get("options") or {})
    missing = []
    if mode >= 3:
        labels = [chr(ord("A") + i) for i in range(width)]
        for label in labels:
            value = str(opts.get(label, "")).strip()
            placeholder = ("图片选项" in value or "OCR选项" in value
                           or "版面试题" in value)
            if not value or placeholder or not _valid_option_cell(
                    value, labels,
                    max_words=80 if width >= 5 else (30 if width == 4 else 16)):
                missing.append(label)
    if not missing:
        return opts, q.get("options_kind") or ("text" if opts else "none"), missing
    placeholder = f"[OCR选项待核对，见第{physical_page}页原图]"
    for label in missing:
        opts[label] = placeholder
    return opts, "image_reference", missing


def _map_placeholder(text: str, local_to_phys: dict[int, int]) -> str:
    def repl(m):
        n = int(m.group(1))
        return f"见第{local_to_phys.get(n, n)}页"
    return re.sub(r"见第(\d+)页", repl, text)


def _clean_ocr_line(text: str) -> str:
    return re.sub(r"\s+", " ", str(text or "")).strip()


def _two_column_choice_fallbacks(
        pages: list[cp.PageLayout], span_local: list[int],
        numbers: list[int],
        locations: dict[int, cp.QuestionLocation],
        width: int) -> dict[int, dict[str, str]]:
    """Recover per-question choices from a left-material/right-options layout.

    Scanned KET/PET pages often place the source notice and A/B/C choices in
    two visual columns.  Generic row grouping merges lines sharing a y band,
    so a line can start with left-column text and defeat the option regex.
    This helper uses OCR word/line boxes and only returns a result when every
    expected label has non-empty text; otherwise the caller keeps an explicit
    review placeholder.
    """
    if width < 3 or not span_local:
        return {}
    labels = [chr(ord("A") + i) for i in range(width)]
    label_re = re.compile(
        r"^([A-H])[’'’.,~|_-]*(?:[.)]\s+|\s+)(.*)$", re.I)
    bare_re = re.compile(r"^([A-H])[a-c]?[.)]?$", re.I)

    def _label_column_xs(values: list[float]) -> list[float]:
        vals = sorted(values)
        if len(vals) > 1 and vals[1] - vals[0] > 120.0:
            vals = vals[1:]
        return vals

    # Option labels share a column x.  Estimate it per page, falling back to a
    # part-wide median so continuation pages still have a split threshold.
    page_splits: dict[int, float] = {}
    all_label_x: list[float] = []
    label_x_values: dict[str, list[float]] = {lab: [] for lab in labels}
    for p in span_local:
        xs: list[float] = []
        for ln in pages[p - 1].lines:
            text = _clean_ocr_line(ln.text)
            broad = label_re.match(text)
            bare = bare_re.match(text)
            valid_broad = bool(broad and broad.group(1).isupper()
                               and broad.group(1).upper() in labels)
            bare_upper = bare.group(1).upper() if bare else ""
            bare_x = float(ln.bbox[0])
            near_label_column = any(abs(bare_x - x) <= 90.0
                                    for x in all_label_x)
            valid_bare = bool(
                bare and ln.bbox[2] - ln.bbox[0] < 14
                and bare_upper in labels
                and (bare.group(1).isupper() or near_label_column))
            label_match = broad if valid_broad else bare if valid_bare else None
            if label_match:
                lab = label_match.group(1).upper()
                x0 = float(ln.bbox[0])
                xs.append(x0)
                all_label_x.append(x0)
                label_x_values[lab].append(x0)
        if xs:
            xs = _label_column_xs(xs)
            page_splits[p] = min(xs) - 20.0
    if not all_label_x:
        return {}
    global_split = min(_label_column_xs(all_label_x)) - 20.0
    label_x: dict[str, float] = {}
    for lab, values in label_x_values.items():
        if values:
            values.sort()
            label_x[lab] = values[len(values) // 2]

    # Matching parts can use bare A/B/C answer columns whose option text is a
    # shared bank above the questions (for example three reader profiles).
    # Recover those column titles only when every label has a nearby header.
    headers: dict[str, str] = {}
    for p in span_local:
        page_locs = [loc for loc in locations.values() if loc.page == p]
        if not page_locs:
            continue
        first_y = min(loc.bbox[1] for loc in page_locs)
        pg = pages[p - 1]
        for ln in pg.lines:
            x0, y0, x1, y1 = ln.bbox
            if y0 < 110 or y1 >= first_y - 8.0:
                continue
            text = _clean_ocr_line(ln.text)
            if (not text or len(text) > 48 or
                    re.match(r"^(?:PART|QUESTIONS?|For each)\b", text, re.I)):
                continue
            center_x = (x0 + x1) / 2.0
            for lab, lx in label_x.items():
                if lab in headers:
                    continue
                if abs(center_x - (lx + 4.0)) <= 42.0:
                    headers[lab] = text
                    break

    ordered = sorted((loc for loc in locations.values()
                     if loc.page in span_local),
                    key=lambda q: (q.page, q.bbox[1], q.number))
    out: dict[int, dict[str, str]] = {}
    for number in numbers:
        loc = locations.get(number)
        if loc is None or loc.page not in span_local:
            continue
        try:
            pos = next(i for i, q in enumerate(ordered)
                       if q.number == number and q.page == loc.page
                       and q.bbox == loc.bbox)
        except StopIteration:
            pos = next((i for i, q in enumerate(ordered)
                        if q.number == number), None)
        nxt = ordered[pos + 1] if pos is not None and pos + 1 < len(ordered) else None

        right_lines: list[tuple[float, str]] = []
        left_lines: list[tuple[float, float, str]] = []
        max_page = nxt.page if nxt is not None else loc.page
        for p in span_local:
            if p < loc.page:
                continue
            if p > max_page:
                break
            pg = pages[p - 1]
            if p == loc.page:
                y_lo = max(45.0, loc.bbox[1] - 5.0)
            else:
                y_lo = 45.0
            if nxt is not None and p == nxt.page:
                y_hi = nxt.bbox[1] - 2.0
            else:
                y_hi = pg.height - 42.0
            split_x = page_splits.get(p, global_split)
            for ln in pg.lines:
                x0, y0, x1, y1 = ln.bbox
                if y1 < y_lo or y0 > y_hi:
                    continue
                text = _clean_ocr_line(ln.text)
                if not text or _is_option_footer_noise(text):
                    continue
                bare_short = bare_re.match(text)
                bare_short = bare_short if (
                    bare_short and bare_short.group(1).upper() in labels) else None
                if len(text) <= 3 and not bare_short:
                    continue
                if (p == loc.page and abs(y0 - loc.bbox[1]) < 3.0
                        and text == str(number)):
                    continue
                center_x = (x0 + x1) / 2.0
                if center_x >= split_x:
                    right_lines.append((y0, x0, x1, text))
                else:
                    # Keep the left source material, but drop a leading printed
                    # question number when OCR merged it into the first line.
                    if p == loc.page and abs(y0 - loc.bbox[1]) < 6.0:
                        text = re.sub(rf"^{number}\s*[.)]?\s+", "", text)
                        if not text or text == str(number):
                            continue
                    if re.match(r"^(?:PART|QUESTIONS?)\b", text, re.I):
                        continue
                    left_lines.append((y0, x0, text))

        prompt: list[str] = []
        options: dict[str, str] = {}
        current: str | None = None
        expected_idx = 0
        for _y, x0, x1, text in sorted(right_lines, key=lambda item: item[0]):
            m = label_re.match(text)
            bare = bare_re.match(text)
            valid_m = bool(m and m.group(1).upper() in labels)
            valid_bare = False
            if bare and x1 - x0 < 14:
                bare_upper = bare.group(1).upper()
                if bare_upper in labels and bare.group(1).isupper():
                    valid_bare = True
                elif bare_upper in labels and bare_upper in label_x:
                    valid_bare = abs(x0 - label_x[bare_upper]) <= 18.0
            m = m if valid_m else None
            bare = bare if valid_bare else None
            m_lab = m.group(1).upper() if m else None
            bare_lab = bare.group(1).upper() if bare else None
            if expected_idx < width and (
                    (m_lab == labels[expected_idx]) or
                    (bare_lab == labels[expected_idx])):
                lab = labels[expected_idx]
                content = m.group(2).strip() if m else ""
                options[lab] = content
                current = lab
                expected_idx += 1
            elif current is not None:
                options[current] = (options[current] + " " + text).strip()
            else:
                prompt.append(text)

        inline_complete = expected_idx == width and all(
            len(options.get(lab, "").strip()) >= 2 for lab in labels)
        inline_complete = inline_complete and all(
            _valid_option_cell(options.get(lab, ""), labels) for lab in labels)
        shared_bank = False
        recovery_type = "ocr_two_column_recovered"
        if len(headers) == width:
            for lab in labels:
                current = options.get(lab, "")
                if not _valid_option_cell(current, labels):
                    options[lab] = headers[lab]
            inline_complete = all(
                _valid_option_cell(options[lab], labels) for lab in labels)
            shared_bank = inline_complete
            recovery_type = "ocr_shared_option_bank_recovered"
        elif not inline_complete:
            continue

        options = {lab: _clean_option_cell(options[lab]) for lab in labels}
        left_text = " ".join(
            text for _y, _x, text in sorted(left_lines, key=lambda t: (t[0], t[1])))
        prompt_text = " ".join(prompt).strip()
        stem = "\n".join(t for t in (left_text.strip(), prompt_text) if t).strip()
        if len(re.sub(r"[^A-Za-z0-9\u4e00-\u9fff]+", "", stem)) < 4:
            continue
        out[number] = {
            "stem": stem[:4000], "options": options,
            "options_kind": "shared_material" if shared_bank else "text",
            "recovery_type": recovery_type,
        }
    return out


def _option_matrix_fallback(
        pages: list[cp.PageLayout], span_local: list[int],
        numbers: list[int], width: int) -> dict[int, dict[str, object]]:
    """Recover a fixed-column A/B/C/D option matrix from a cloze page.

    PET Reading Part 5 prints one option row per question.  The first cell can
    merge a question number, OCR noise and the A label (``22 =A trouble``),
    while a C label may be misread as ``¢``.  This helper aligns cells by x
    column and y row instead of requiring a clean label on every cell.  It
    returns a candidate only when every column has a non-empty option text.
    """
    if width not in (3, 4):
        return {}
    labels = [chr(ord("A") + i) for i in range(width)]
    clear_re = re.compile(
        r"^(\d+\s*[)\-]?\s*)?[=~_|_-]*([A-D])[.)]?\s+(.+)$", re.I)

    clear: list[dict[str, Any]] = []
    for p in span_local:
        pg = pages[p - 1]
        for ln in pg.lines:
            text = _clean_ocr_line(ln.text)
            m = clear_re.match(text)
            if not m:
                continue
            lab = m.group(2).upper()
            if lab not in labels:
                continue
            number = int(m.group(1).rstrip(" )-")) if m.group(1) else None
            clear.append({"p": p, "ln": ln, "number": number,
                          "label": lab, "text": m.group(3).strip()})
    if len(clear) < width:
        return {}

    centers: dict[str, float] = {}
    for lab in labels:
        xs = [c["ln"].bbox[0] for c in clear if c["label"] == lab]
        if not xs:
            return {}
        xs.sort()
        centers[lab] = xs[len(xs) // 2]
    min_y = min(c["ln"].bbox[1] for c in clear)

    candidates: list[dict[str, Any]] = []
    for p in span_local:
        pg = pages[p - 1]
        for ln in pg.lines:
            text = _clean_ocr_line(ln.text)
            if not text or len(text) > 45:
                continue
            if ln.bbox[1] < min_y - 20:
                continue
            for lab in labels:
                if abs(ln.bbox[0] - centers[lab]) <= max(
                        55.0, (pg.width / width) * 0.18):
                    rest = re.sub(r"^\d+\s*[)\-]?\s*", "", text)
                    rest = re.sub(rf"^[=~_|_-]*{lab}[.)]?\s*", "", rest, flags=re.I)
                    rest = re.sub(r"^[=~_|_-]+", "", rest)
                    rest = re.sub(r"^[^A-Za-z0-9]+", "", rest)
                    rest = _clean_option_footer(rest)
                    rest = re.sub(r"^[A-Za-z0-9_]+[_\s]+", "", rest)
                    rest = re.sub(r"^[A-Za-z]_\s+", "", rest)
                    if not _valid_option_cell(rest, labels, max_words=4):
                        continue
                    num_match = re.match(r"^(\d+)\s*[)\-]?", text)
                    candidates.append({
                        "p": p, "ln": ln,
                        "number": int(num_match.group(1)) if num_match else None,
                        "label": lab, "text": rest,
                    })
                    break

    rows: list[dict[str, Any]] = []
    for cell in sorted(candidates, key=lambda c: (c["p"], c["ln"].bbox[1], c["ln"].bbox[0])):
        cy = (cell["ln"].bbox[1] + cell["ln"].bbox[3]) / 2.0
        row = next((r for r in rows
                    if r["p"] == cell["p"] and abs(r["cy"] - cy) <= 12.0), None)
        if row is None:
            rows.append({"p": cell["p"], "cy": cy, "cells": [cell]})
        else:
            row["cells"].append(cell)
            row["cy"] = sum((x["ln"].bbox[1] + x["ln"].bbox[3]) / 2.0
                            for x in row["cells"]) / len(row["cells"])

    out: dict[int, dict[str, object]] = {}
    for row in rows:
        by_label: dict[str, dict[str, Any]] = {}
        for cell in row["cells"]:
            by_label.setdefault(cell["label"], cell)
        if set(by_label) != set(labels):
            continue
        number = next((c["number"] for c in by_label.values() if c["number"] is not None), None)
        if number not in numbers:
            continue
        options = {lab: by_label[lab]["text"] for lab in labels}
        if len(set(options.values())) < width:
            continue
        out[number] = {
            "options": options,
            "options_kind": "text",
            "recovery_type": "ocr_option_matrix_recovered",
        }
    return out


def _grid_two_by_two_fallback(pages: list[cp.PageLayout], span_local: list[int],
                              numbers: list[int]) -> dict[int, dict[str, object]]:
    """Recover four A-D descriptions laid out as a 2x2 option grid.

    PET Reading Part 3 sometimes prints the last question's four descriptions
    in a two-column, two-row box. OCR may keep the A-D labels, lose them but
    keep narrow vertical bar marks, or read a label as a repeated letter such
    as ``Cc``. Cell order is A top-left, B top-right, C bottom-left,
    D bottom-right.
    """
    bar_tokens = {"|", "¦", "│", "∥", "丨"}
    marker_re = re.compile(r"^([A-D])[a-c]?[.)]?$", re.I)
    combined_re = re.compile(r"^([A-D])([A-D])$", re.I)
    label_markers: list[dict[str, Any]] = []
    bar_markers: list[dict[str, Any]] = []
    combined: list[dict[str, Any]] = []

    def _cluster(values: list[float], tolerance: float = 15.0) -> list[float]:
        groups: list[list[float]] = []
        for value in sorted(values):
            if not groups or value - groups[-1][-1] > tolerance:
                groups.append([value])
            else:
                groups[-1].append(value)
        return [sum(group) / len(group) for group in groups]

    for p in span_local:
        pg = pages[p - 1]
        for ln in pg.lines:
            text = _clean_ocr_line(ln.text).strip()
            if text in bar_tokens:
                bar_markers.append({"p": p, "x": float(ln.bbox[0]),
                                    "y": float(ln.bbox[1]), "known": None})
                continue
            match = marker_re.match(text)
            if match and ln.bbox[2] - ln.bbox[0] < 14:
                label_markers.append({"p": p, "x": float(ln.bbox[0]),
                                      "y": float(ln.bbox[1]),
                                      "known": match.group(1).upper()})
                continue
            pair = combined_re.match(text)
            if pair and ln.bbox[3] - ln.bbox[1] < 12:
                combined.append({"p": p, "y": float(ln.bbox[1]),
                                 "chars": [pair.group(1).upper(),
                                           pair.group(2).upper()]})

    markers: list[dict[str, Any]] = []
    if len(label_markers) == 2 and len(combined) == 1:
        xs = _cluster([b["x"] for b in label_markers])
        ys = _cluster([b["y"] for b in label_markers])
        if len(xs) == 2 and len(ys) >= 1:
            line = combined[0]
            existing_y = ys[0] if len(ys) == 1 else (ys[0] if ys[0] < ys[1] else ys[1])
            top_y = line["y"] if line["y"] < existing_y else existing_y
            bottom_y = existing_y if top_y == line["y"] else line["y"]
            markers.extend(label_markers)
            for col, known in enumerate(line["chars"]):
                markers.append({"p": line["p"], "x": xs[col],
                                "y": top_y, "known": known})
    elif not combined:
        markers = label_markers + bar_markers

    if len(markers) != 4:
        return {}

    xs = _cluster([b["x"] for b in markers])
    ys = _cluster([b["y"] for b in markers])
    if len(xs) != 2 or len(ys) != 2:
        return {}

    positions: dict[str, dict[str, Any]] = {}
    for b in markers:
        col = min(range(2), key=lambda i: abs(b["x"] - xs[i]))
        row = min(range(2), key=lambda i: abs(b["y"] - ys[i]))
        inferred = chr(ord("A") + {(0, 0): 0, (0, 1): 1, (1, 0): 2,
                                   (1, 1): 3}[(row, col)])
        positions[b["known"] or inferred] = b
    if len(positions) != 4:
        return {}

    options: dict[str, str] = {}
    for lab in "ABCD":
        b = positions[lab]
        pg = pages[b["p"] - 1]
        col = 0 if lab in ("A", "C") else 1
        row = 0 if lab in ("A", "B") else 1
        x0 = xs[0] + 12 if col == 0 else xs[1] + 12
        x1 = xs[1] - 12 if col == 0 else pg.width - 20
        y0 = ys[0] - 2 if row == 0 else ys[1] - 2
        y1 = ys[1] - 8 if row == 0 else pg.height - 70
        pieces: list[tuple[float, float, str]] = []
        for ln in pg.lines:
            text = _clean_ocr_line(ln.text)
            if not text or text in bar_tokens or marker_re.match(text):
                continue
            lx0, ly0, lx1, ly1 = ln.bbox
            if lx1 < x0 - 3 or lx0 > x1 + 3 or ly1 < y0 - 3 or ly0 > y1 + 3:
                continue
            pieces.append((ly0, lx0, text))
        value = " ".join(t for _y, _x, t in sorted(pieces))
        options[lab] = _clean_option_cell(value)

    labels = ["A", "B", "C", "D"]
    if not all(_valid_option_cell(options[lab], labels, max_words=30)
               for lab in labels):
        return {}
    if len(set(options.values())) < 4:
        return {}
    return {numbers[-1]: {
        "options": options,
        "options_kind": "text",
        "recovery_type": "ocr_two_column_recovered",
    }}


def _clean_stem_number(text: str) -> str:
    value = re.sub(r"^\d{1,3}\s+", "", str(text or "")).strip()
    return re.sub(r"\s+", " ", value)


def _clean_matching_stem(text: str) -> str:
    """Remove empty answer-box OCR noise from matching-part person stems."""
    value = _clean_ocr_line(text)
    value = re.sub(r"\s*\[[^\]]*\]\s*$", "", value)
    value = re.sub(r"\s+[A-Z]{1,3}\](?:\s*[\[\]|])*$", "", value)
    value = re.sub(r"\s+[A-H]{1,2}\]?\s*$", "", value)
    value = re.sub(r"\s*[\[\]|][\[\]|\sA-H]*$", "", value)
    return value.strip(" \t\r\n-—~·")


def _clean_option_footer(value: str) -> str:
    """Cut printed answer-sheet page references and OCR gutter noise from a bank."""
    value = _clean_ocr_line(value)
    value = re.sub(r"\((?:\d+|[A-H])\)", " ", value)
    value = re.sub(r"^\s*\d+\)\s*", "", value)
    value = re.sub(r"^\s*[()]\s*", "", value)
    value = value.replace("|", " ")
    footer_re = (
        r"\s*[>|@\]\[»]+\s*(?:/\s*\d+|p\s*\.\s*\d+[)\s]*|\d+p\.\s*\d+)"
        r"|\s*p\s*\.\s*\d+[)\s]*\s*\d*"
        r"|\s+/\s*\d+[)\s]*\s*\d*"
        r"|\s+\d+\s*/\s*(?:@\s*)?p?\s*\.\s*\d+"
    )
    value = re.split(footer_re, value, maxsplit=1)[0]
    value = re.sub(r"[\s»|@\[\]{}¢£$€#/\\\d]+$", "", value)
    return value.strip(" \t\r\n-—~·>|")


def _strip_leading_label(value: str) -> str:
    text = _clean_ocr_line(value)
    text = re.sub(r"^[=~_|_-]*[A-D][’'’]?[.)]?\s*", "", text)
    text = re.sub(r"^[^A-Za-z0-9]+", "", text)
    return text.strip(" \t\r\n-—~·")


def _is_option_footer_noise(text: str) -> bool:
    t = _clean_ocr_line(text)
    if re.fullmatch(r"\d{1,3}", t):
        return True
    if re.search(
        r"[>|@\]\[»]+\s*(?:/\s*\d+|p\s*\.\s*\d+[)\s]*|\d+p\.\s*\d+)"
        r"|p\s*\.\s*\d+[)\s]*", t, re.I):
        return True
    return bool(re.fullmatch(r"[=~|@#/\\\[\]{}¢£$€#\d]+", t))


def _clean_option_cell(value: str) -> str:
    """Normalize OCR gutter bars, page footers and leading labels for one option."""
    text = _strip_leading_label(value)
    text = _clean_option_footer(text)
    text = re.sub(r"^[_~\s]+", "", text)
    text = re.sub(r"\s+[;!?]+\s*", " ", text)
    text = re.sub(r"[;!?]+$", "", text)
    text = re.sub(r"\s+[a-z]\s*$", "", text)
    text = re.sub(r"\s+", " ", text)
    return text.strip(" \t\r\n-—~·>|")


def _valid_option_cell(value: str, labels: list[str], max_words: int = 16) -> bool:
    """Reject cells that joined another option row or kept OCR label noise."""
    text = _clean_option_cell(value)
    if len(text.split()) > max_words:
        return False
    if re.search(r"\b[A-H][.)]\b", text):
        return False
    if re.search(r"[=~|¢£$€\[\]{}@#\\/]{1,}", text):
        return False
    return len(re.sub(r"[^A-Za-z0-9]+", "", text)) >= 2


def _matching_bank_fallback(
        pages: list[cp.PageLayout], span_local: list[int],
        numbers: list[int],
        locations: dict[int, cp.QuestionLocation],
        width: int) -> dict[int, dict[str, object]]:
    """Recover a part-wide A-H option bank (KET Listening Part 5 style).

    The bank is printed once in a right column while each left-column item is
    a person/category.  Options are not repeated beside every question, so the
    per-question y-window parser reports missing C/D/... labels.  Only complete
    sequential banks are accepted; callers retain review placeholders otherwise.
    """
    if width < 5 or not span_local:
        return {}
    labels = [chr(ord("A") + i) for i in range(width)]
    bare_re = re.compile(r"^([A-H])(?:\1)?[._)~|]*$", re.I)
    labeled_re = re.compile(r"^([A-H])[._)~|]*\s+(.+)$")
    skip_re = re.compile(
        r"^(?:PART|QUESTIONS?|For each|You will hear|You now have|"
        r"Listening test audio|Example:?)\b", re.I)

    for p in span_local:
        pg = pages[p - 1]
        label_rows = []
        for ln in pg.lines:
            text = _clean_ocr_line(ln.text)
            m = bare_re.match(text) or labeled_re.match(text)
            if not m:
                continue
            x0, y0, x1, y1 = ln.bbox
            initial = m.group(2).strip() if m.lastindex >= 2 else ""
            label_rows.append((y0, x0, x1, y1, m.group(1).upper(), ln, initial))
        label_rows.sort(key=lambda r: (r[0], r[1]))

        chosen = None
        for start in range(0, max(0, len(label_rows) - width + 1)):
            window = label_rows[start:start + width]
            if [r[4] for r in window] == labels:
                ys = [r[0] for r in window]
                paired = all(
                    b - a >= 0 and (b - a >= 8 or abs(
                        window[k + 1][1] - window[k][1]) > 20)
                    for k, (a, b) in enumerate(zip(ys, ys[1:]))
                )
                if paired:
                    chosen = window
                    break
        if chosen is None:
            continue

        label_xs = sorted(r[1] for r in chosen)
        two_columns = (
            label_xs[0] < pg.width * 0.42 and label_xs[-1] >= pg.width * 0.42)
        split_x = pg.width * 0.42 if two_columns else pg.width

        def in_same_column(x0: float, label_x0: float) -> bool:
            if not two_columns:
                return True
            return x0 < split_x if label_x0 < split_x else x0 >= split_x

        options: dict[str, str] = {}
        valid = True
        for i, (_y0, lx0, lx1, _ly1, lab, label_line, initial) in enumerate(chosen):
            cy = (label_line.bbox[1] + label_line.bbox[3]) / 2.0
            same_column = sorted(
                (r for r in chosen if in_same_column(r[1], lx0)),
                key=lambda r: r[0])
            col_pos = next(k for k, r in enumerate(same_column)
                           if r[5] is label_line)
            next_y = (same_column[col_pos + 1][0]
                      if col_pos + 1 < len(same_column) else pg.height - 48.0)
            pieces: list[tuple[float, float, str]] = []
            if initial:
                pieces.append((label_line.bbox[1], lx0 + 14, initial))
            for ln in pg.lines:
                if ln is label_line:
                    continue
                x0, y0, x1, y1 = ln.bbox
                text = _clean_ocr_line(ln.text)
                if not text or skip_re.match(text):
                    continue
                if not in_same_column(x0, lx0):
                    continue
                if y0 > pg.height - 85:
                    continue
                if y1 < label_line.bbox[1] - 4 or y0 > next_y + 2:
                    continue
                line_cy = (y0 + y1) / 2.0
                same_row = (
                    abs(line_cy - cy) <= max(7.0, (label_line.bbox[3] - label_line.bbox[1]) * 0.7)
                    and x0 >= lx1 - 3 and x0 - lx1 <= 48)
                wrapped_below = (
                    x0 >= lx0 + 14 and y0 >= label_line.bbox[3] - 3 and y1 <= next_y + 2
                    and not bare_re.match(text))
                if same_row or wrapped_below:
                    text = re.sub(r"\s*[>|]\s*p\.\d+.*$", "", text).strip()
                    if text:
                        pieces.append((y0, x0, text))
            value = " ".join(t for _y, _x, t in sorted(pieces)).strip()
            value = _clean_option_footer(value)
            value = re.sub(r"\s*~\s*", " - ", value)
            value = re.sub(r"^[_~\s]+", "", value)
            if len(re.sub(r"[^A-Za-z0-9]+", "", value)) < 2:
                valid = False
                break
            options[lab] = value

        values = list(options.values())
        if not valid or len(options) != width or len(set(values)) < width - 1:
            continue

        question_numbers = list(numbers)
        return {
            n: {
                "stem_cleaner": "matching",
                "options": dict(options),
                "options_kind": "shared_material",
                "recovery_type": "ocr_shared_matching_bank_recovered",
            }
            for n in question_numbers
        }
    return {}


def build_scanned_part(*, view: RoleView, span_local: list[int], part_no: int,
                       mode: int, expected: Any, numbers: list[int],
                       listening: bool, audio_files: list[str],
                       audio_meta: dict[str, dict], part_count: int,
                       minutes: int | None = None,
                       ) -> tuple[dict, list[dict]]:
    """Extract one scanned part from OCR cache. Returns (payload, flags)."""
    flags: list[dict] = []
    pages = view.pages
    local_to_phys = {i + 1: p for i, p in enumerate(view.physical)}
    phys_span = [local_to_phys[p] for p in span_local]
    heading = _heading(pages, span_local, part_no)
    wl = _word_limit(pages, span_local)

    if mode < 0:
        prompt_text = "\n".join(pages[p - 1].text for p in span_local).strip()
        summary = ""
        if isinstance(expected, (list, tuple)) and expected:
            summary = " ".join(str(x) for x in expected).strip()
        elif expected:
            summary = str(expected).strip()
        # Speaking prompts keep the independently authored task summary as the
        # requirement; the full OCR page stays in prompt_text/material_text.
        # Writing parts keep the OCR page requirement unless it is too short.
        if mode == -2 and summary:
            requirement = summary
        else:
            requirement = prompt_text[:4000] if len(prompt_text) >= 20 else summary
        if not wl and mode == -1:
            m = re.search(r"(\d+)\s*(?:[–\-—]\s*(\d+))?\s*words?\b",
                          requirement, re.I)
            if m:
                wl = {"min": int(m.group(1)),
                      "max": int(m.group(2)) if m.group(2) else None,
                      "text": m.group(0)}
        if not wl and mode == -1:
            wl = {"min": 25, "max": None, "text": "Write 25 words or more."}
        sub = {
            "requirement": requirement,
            "word_limit": wl,
            "minutes": minutes,
            "prompt_pages": phys_span,
            "prompt_text": prompt_text[:12000],
        }
        # For speaking parts with expected prompt summaries, retain the
        # independent requirement text in prompt_text when OCR is too short.
        if len(requirement.strip()) < 10 and isinstance(expected, (list, tuple)):
            sub["requirement"] = " ".join(str(x) for x in expected)[:4000]
        material_text = prompt_text or " ".join(str(expected))
        material_pages = [{
            "page": local_to_phys[p], "bbox": [0, 0, pages[p - 1].width, pages[p - 1].height],
            "text": pages[p - 1].text[:4000],
        } for p in span_local]
        return {
            "part_no": part_no, "mode": mode, "heading": heading,
            "pages": phys_span, "choices": 0, "word_limit": wl,
            "heading_minutes": minutes, "material_text": material_text,
            "material_pages": material_pages, "subjective": sub,
            "questions": [],
        }, flags

    width = 8 if mode == 8 else (mode if mode >= 3 else 0)
    items, found, recovered = _anchor_lines(pages, span_local, numbers)
    locations: dict[int, cp.QuestionLocation] = {}
    for number in numbers:
        idx = found.get(number)
        if idx is None:
            # no OCR content lines at all: anchor the page origin
            page_no = span_local[0]
            pg = pages[page_no - 1]
            loc = cp.QuestionLocation(number, page_no,
                                      (0.0, 0.0, pg.width, pg.height))
            flags.append({"type": "ocr_page_bbox", "q_no": number,
                          "page": local_to_phys[page_no]})
        else:
            p, ln, _txt = items[idx]
            loc = cp.QuestionLocation(number, p, tuple(ln.bbox))
            if number in recovered:
                flags.append({"type": "ocr_anchor_recovered", "q_no": number,
                              "page": local_to_phys[p]})
        locations[number] = loc

    layout = cp.PartLayout(
        part=part_no, pages=span_local, question_numbers=list(numbers),
        locations=locations, choices=width, word_limit=wl,
        heading_minutes=[minutes] if minutes else None, heading=heading)
    column_choices = (_two_column_choice_fallbacks(
        pages, span_local, numbers, locations, width)
        if width >= 3 else {})
    if width == 4:
        grid_choices = _grid_two_by_two_fallback(pages, span_local, numbers)
        for number, candidate in grid_choices.items():
            existing = column_choices.get(number)
            existing_options = existing.get("options", {}) if existing else {}
            if not existing or len(existing_options) < 4:
                column_choices[number] = candidate
    if width >= 5:
        matching_choices = _matching_bank_fallback(
            pages, span_local, numbers, locations, width)
        for number, candidate in matching_choices.items():
            existing = column_choices.get(number)
            if existing:
                merged = dict(existing)
                merged["options"] = dict(candidate["options"])
                merged["options_kind"] = candidate.get(
                    "options_kind", existing.get("options_kind", "text"))
                merged["recovery_type"] = candidate.get(
                    "recovery_type", existing.get("recovery_type"))
                column_choices[number] = merged
            else:
                column_choices[number] = candidate
    if width in (3, 4):
        matrix_choices = _option_matrix_fallback(
            pages, span_local, numbers, width)
        for number, candidate in matrix_choices.items():
            column_choices.setdefault(number, candidate)
    extracted = extractor.extract_part(
        pages, layout, mode=mode, expected_keys=expected)

    expected_items = list(expected) if isinstance(expected, str) else list(expected)
    key_by_no = dict(zip(numbers, expected_items))
    by_no = {q["number"]: q for q in extracted["questions"]}
    out_questions = []
    for pos, number in enumerate(numbers):
        q = by_no.get(number) or {}
        page_local = q.get("page") or locations[number].page
        page_phys = local_to_phys.get(page_local, view.slice_start + page_local - 1)
        bbox = q.get("bbox") or locations[number].bbox
        stem = (q.get("stem") or "").strip()
        stem_kind = q.get("stem_kind") or "text"
        if not stem:
            stem = f"[OCR题干待核对，见第{page_phys}页原图]"
            stem_kind = "image_reference"
            flags.append({"type": "ocr_stem_fallback", "q_no": number,
                          "page": page_phys})
        elif "见第" in stem:
            stem = _map_placeholder(stem, local_to_phys)
        stem = _map_placeholder(stem, local_to_phys)
        stem = _clean_stem_number(stem)
        if mode == 8:
            matching_cleaned = _clean_matching_stem(stem)
            if matching_cleaned:
                stem = matching_cleaned
        options, options_kind, missing = _fallbacks_for_options(
            q, mode, width, page_phys)
        column_recovered = None
        if missing and column_choices.get(number):
            candidate = column_choices[number]
            recovered_q = {**q, "options": dict(candidate["options"])}
            recovered_options, recovered_kind, still_missing = (
                _fallbacks_for_options(
                    recovered_q, mode, width, page_phys))
            if not still_missing:
                column_recovered = candidate
                if candidate.get("stem"):
                    stem = _clean_stem_number(candidate["stem"])
                    stem_kind = "text"
                elif candidate.get("stem_cleaner") == "matching":
                    cleaned_stem = _clean_matching_stem(stem)
                    if len(re.sub(r"[^A-Za-z0-9]+", "", cleaned_stem)) >= 2:
                        stem = cleaned_stem
                        stem_kind = "text"
                options = recovered_options
                options_kind = candidate.get("options_kind", "text")
                missing = []
                flags.append({"type": candidate.get(
                    "recovery_type", "ocr_two_column_recovered"),
                              "q_no": number, "page": page_phys})
        short_name = (
            mode == 8 and re.fullmatch(r"[A-Z][a-z]{1,2}", stem or ""))
        if not short_name and (
                len(re.sub(r"[^A-Za-z0-9\u4e00-\u9fff]+", "", stem)) < 4
                or re.match(r"^\s*A[\s_.\-]", stem)):
            flags.append({"type": "ocr_stem_suspect", "q_no": number,
                          "page": page_phys, "preview": stem[:60]})
        if missing:
            flags.append({"type": "ocr_options_incomplete", "q_no": number,
                          "page": page_phys, "labels": missing})
        options = {k: _map_placeholder(str(v), local_to_phys)
                   for k, v in options.items()}
        if not missing and mode >= 3 and any(
                any(tag in str(v) for tag in ("图片选项", "OCR选项", "版面试题"))
                for v in options.values()):
            options_kind = "image_reference"
            flags.append({"type": "ocr_options_reference", "q_no": number,
                          "page": page_phys})
        expected_item = key_by_no.get(number, "")
        if isinstance(expected, str):
            letter = expected[pos] if pos < len(expected) else ""
            raw = letter
            variants = [letter] if letter else []
        else:
            raw = str(expected_item)
            variants = cp.answer_variants(raw) or [raw]
        audio_refs: list[dict] = []
        if listening:
            plan = cp.audio_plan(audio_files, part_count, part_no, numbers)
            names = []
            for item in plan:
                if item["number"] == number:
                    f = item["file"]
                    names = list(f) if isinstance(f, list) else [f]
            for fname in names:
                meta = audio_meta.get(fname)
                if meta:
                    audio_refs.append(dict(meta))
        out_questions.append({
            "number": number, "stem": stem, "stem_kind": stem_kind,
            "options": options if mode >= 3 else {},
            "options_kind": options_kind if mode >= 3 else "none",
            "answer_raw": raw, "answer_variants": variants,
            "page": page_phys, "bbox": list(bbox),
            "audio_refs": audio_refs,
        })
        if q.get("missing_anchor"):
            flags.append({"type": "ocr_anchor_recovered", "q_no": number,
                          "page": page_phys})

    material_text = "\n".join(
        pages[p - 1].text for p in span_local).strip()
    material_pages = [{
        "page": local_to_phys[p],
        "bbox": [0, 0, pages[p - 1].width, pages[p - 1].height],
        "text": pages[p - 1].text[:4000],
    } for p in span_local]
    payload = {
        "part_no": part_no, "mode": mode, "heading": heading,
        "pages": phys_span, "choices": width,
        "word_limit": wl, "heading_minutes": [minutes] if minutes else None,
        "material_text": material_text, "material_pages": material_pages,
        "subjective": extracted.get("subjective") if mode < 0 else None,
        "questions": out_questions,
    }
    return payload, flags


def key_page_index(full_pages: list[cp.PageLayout], role: str) -> list[int]:
    out = []
    for pg in full_pages:
        head = re.sub(r"\s+", " ", pg.text[:140]).lower()
        if role == "reading":
            ok = ("reading" in head and "answer" in head and
                  "sample answer" not in head and "writing question" not in head)
        elif role == "listening":
            ok = "listening" in head and "answer" in head
        else:
            ok = False
        if ok:
            out.append(pg.page)
    return out


def key_evidence(full_pages: list[cp.PageLayout], role: str,
                 specs: list[Any]) -> dict[str, Any]:
    """Cross-check independent expected keys against OCR key pages.

    Evidence is intentionally reported as matched/missing only; a missing OCR
    token never turns an expected answer into a failure because OCR misreads
    digits/letters. Items with missing evidence are returned for review.
    """
    pages = [p for p in full_pages if p.page in set(key_page_index(full_pages, role))]
    text = re.sub(r"\s+", " ",
                  " ".join(cp._normalize_text(p.text) for p in pages)).lower()
    table = expected_number_table(specs)
    matched = 0
    total = 0
    missing: list[dict[str, Any]] = []
    for idx, (_, mode, expected) in enumerate(specs, 1):
        if mode < 0:
            continue
        numbers = table[idx - 1]
        items = list(expected) if isinstance(expected, str) else list(expected)
        for pos, number in enumerate(numbers):
            total += 1
            item = items[pos] if pos < len(items) else ""
            if isinstance(expected, str):
                letter = str(item).lower()
                pat = (rf"(?<![0-9]){number}\s*[.)]?\s*[^a-z0-9]{{0,3}}"
                       rf"{letter}(?![a-z])")
                ok = bool(re.search(pat, text)) or bool(re.search(
                    rf"(?<![0-9]){number}{letter}(?![a-z])", text))
            else:
                variants = cp.answer_variants(str(item)) or [str(item)]
                ok = False
                for variant in variants:
                    norm = re.sub(r"[^a-z0-9]+", "", variant.lower())
                    if not norm:
                        continue
                    for m in re.finditer(rf"(?<![0-9]){number}(?![0-9])", text):
                        window = re.sub(
                            r"[^a-z0-9]+", "", text[m.start():m.start() + 48])
                        if norm in window:
                            ok = True
                            break
                    if ok:
                        break
            if ok:
                matched += 1
            else:
                missing.append({"part": idx, "q_no": number,
                                "expected": str(item)})
    return {
        "role": role,
        "key_pages": key_page_index(full_pages, role),
        "matched": matched, "total": total, "missing": missing,
    }


def load_source(full_loader_cache, pdf_path):
    """Small wrapper kept for callers that inject a cache directory."""
    return load_review_pages(pdf_path, full_loader_cache)
