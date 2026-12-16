"""Fill missing course pages offline from their exact, versioned TapBook images."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import logging
import os
from pathlib import Path
import re
from statistics import mean, median
import subprocess
from tempfile import NamedTemporaryFile

from PIL import Image

from app.services import tapbook_vision as vision

log = logging.getLogger(__name__)
_VERSION = 1
# Match the whole page before selecting the large print: a copyright page can
# contain valid-looking sentences and the smallest line may be its only clue.
_SKIP_PAGE = re.compile(
    r"www\.|\.com\b|\b(?:copyright|all rights reserved|photo credits?|"
    r"(?:written|retold|illustrated|photographs?|illustrations) by|leveled book|"
    r"reading recovery|fountas|pinnell|correlation|glossary|table of contents|"
    r"index|words to know|focus question|connections|discussion questions?|"
    r"answer key|worksheet|comprehension quiz|vocabulary practice)\b|\(\s*(?:n|v|adj)\.\s*\)",
    re.I,
)
_BAD = re.compile(r"\b[A-Z]{3,}\b|[a-z][A-Z]{2,}|[A-Za-z]\d|\d[A-Za-z]{3,}|"
                  r"\.{3}|[^A-Za-z0-9\s.,'’‘”“\"?!:;()–—-]")
_END = re.compile(r'[.!?][”"’]?$')


def _read_lines(tsv: str):
    lines = {}
    height = 0
    for row in csv.DictReader(io.StringIO(tsv), delimiter="\t", quoting=csv.QUOTE_NONE):
        if row["level"] == "1":
            height = int(row["height"])
        if row["level"] == "5" and row["text"].strip():
            key = (row["block_num"], row["par_num"], row["line_num"])
            lines.setdefault(key, []).append(row)
    if height <= 0:
        raise ValueError("missing OCR page dimensions")
    for words in lines.values():
        text = " ".join(w["text"] for w in words)
        size = median(int(w["height"]) for w in words)
        top = min(int(w["top"]) for w in words) / height
        conf = mean(float(w["conf"]) for w in words)
        yield text, size, top, conf


def _sentences(text: str, title: str) -> list[str]:
    result = []
    for part in re.split(r'(?:(?<=[.!?])|(?<=[.!?][”"’]))\s+(?=[“"‘]?[A-Z])', text):
        if (not re.match(r'^[“"‘]?[A-Z]', part) or not _END.search(part)
                or part.casefold().rstrip(".?!") == title or len(part) > 260
                or re.match(r'^[“"‘]?[B-HJ-Z] ', part)
                or len(re.findall(r"[A-Za-z]+", part)) < 2
                or re.search(r"\b(?:Mr|Mrs|Ms|Dr|St|Jr|Sr)\.$", part)):
            continue
        result.append(part)
    return result


def _clean(tsv: str, title: str) -> str:
    rows = list(_read_lines(tsv))
    if (_SKIP_PAGE.search(" ".join(t for t, *_ in rows))
            or any(re.search(r"©\s*\w", t) for t, *_ in rows)):
        return ""
    title = title.casefold().strip().rstrip(".?!")
    # Use the page's print size, not a fixed crop: the body can be above the
    # picture, below it, or take up the full page. Small type is usually a
    # caption. Discard a doubtful line as a unit, never guess missing words.
    sizes = [size for text, size, top, conf in rows if top < .91 and conf >= 85
             and len(text.split()) >= 2 and not _BAD.search(text)]
    if not sizes:
        return ""
    minimum = median(sizes) * .85
    passages = [""]
    for i, (text, size, top, conf) in enumerate(rows):
        following = rows[i + 1][0] if i + 1 < len(rows) else ""
        if (re.search(r"\bdo\b", text, re.I)
                and re.search(r"\bdo you know\b", text + " " + following, re.I)):
            if any(passages):
                break  # Sidebar text and main columns often overlap below here.
            continue
        if (conf < 85 or top > .91 or size < minimum or _BAD.search(text)
                or re.search(r"\blevel\s+\S", text, re.I) or text.isdigit()
                or text.casefold().rstrip(".?!") == title):
            passages.append("")
            continue
        if not passages[-1] and not re.match(r'^[“"‘]?[A-Z]', text):
            # A broken sentence may end mid-line. Only resume where a new
            # sentence clearly continues onto subsequent body lines.
            boundary = re.search(r"[.!?] +(?=[A-Z])", text)
            if not boundary or _END.search(text):
                continue
            text = text[boundary.end():]
        # A separate section title or a short, unpunctuated photo label.
        if (not passages[-1] and not _END.search(text) and len(text.split()) <= 9
                and not re.search(r"[,;:]$", text) and i + 1 < len(rows)
                and re.match(r"^[A-Z]", rows[i + 1][0])
                and (all(w[0].isupper() or w in {"the", "and", "a", "of", "in", "to"}
                         for w in text.split()) or rows[i + 1][2] - top > .045)):
            continue
        passages[-1] = (passages[-1] + " " + text).strip()
    return " ".join(s for p in passages for s in _sentences(p, title))


def _recognize(raw: bytes) -> str:
    with Image.open(io.BytesIO(raw)) as im:
        if im.width * im.height > vision._MAX_PIXELS:
            raise ValueError("oversized page")
        im.thumbnail((1800, 1800), Image.Resampling.LANCZOS)
        image = io.BytesIO()
        im.convert("L").save(image, format="PNG")
    proc = subprocess.run(
        ["tesseract", "stdin", "stdout", "-l", "eng", "--psm", "3", "tsv"],
        input=image.getvalue(), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        check=True, timeout=20, env={**os.environ, "OMP_THREAD_LIMIT": "1"},
    )
    return proc.stdout.decode("utf-8")


def _page(directory: Path, book: dict, index: int, image: str, cache: Path) -> str:
    path = vision._candidate_image(directory, image)
    if path is None:
        return ""
    # OSS keys contain the PDF revision. An in-place local image replacement
    # must also invalidate the old OCR, even if its file name hasn't changed.
    local = path.stat().st_mtime_ns if path.exists() else None
    title = str(book.get("title") or "")
    key = [_VERSION, directory.name, book.get("source_sha256"), title, index, image, local]
    digest = hashlib.sha256(json.dumps(key).encode()).hexdigest()
    target = cache / f"{digest}.json"
    try:
        record = json.loads(target.read_text(encoding="utf8"))
        if isinstance(record, dict) and isinstance(record.get("text"), str):
            return record["text"]
    except (FileNotFoundError, ValueError):
        pass
    raw = vision._read_image(directory, image)
    if not raw:
        return ""
    text = _clean(_recognize(raw), title)
    # A confirmed non-story page is worth caching. Missing images and OCR
    # failures are not: retry those on the next run.
    cache.mkdir(parents=True, exist_ok=True)
    tmp = NamedTemporaryFile(dir=cache, mode="w", delete=False, encoding="utf8")
    try:
        with tmp:
            json.dump({"page": index + 1, "image": image, "text": text}, tmp, ensure_ascii=False)
        os.replace(tmp.name, target)
    finally:
        Path(tmp.name).unlink(missing_ok=True)
    return text


def supplement(directory: Path, book: dict, pages: list[str], cache: Path) -> list[str]:
    """Offline only. Keep trusted text and the exact page offsets, including blanks."""
    result = pages.copy()
    for i, page in enumerate(book.get("pages") or []):
        # Match the RAZ course compiler's exclusion of cover/title pages.
        if len(result) >= 7 and i < 2:
            continue
        if i >= len(result) or result[i].strip() or not isinstance(page, dict):
            continue
        try:
            result[i] = _page(directory, book, i, page.get("image"), cache / directory.name)
        except (OSError, ValueError, subprocess.SubprocessError, Image.DecompressionBombError) as exc:
            log.warning("Course OCR skipped %s page %d (%s)", directory.name, i + 1, type(exc).__name__)
    return result
