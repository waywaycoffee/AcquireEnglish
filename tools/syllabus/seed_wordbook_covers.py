"""Search word-book covers, then AI-generate anything still missing.

Every syllabus book (first-party bands, vault lilinji imports, cloud catalog)
gets a jacket without rewriting its word list. Results land in the sidecar
registry ``services/api/data/syllabus/_covers/registry.json`` and as JPEGs
under OSS ``media/misc/wordbook-covers/{id}.jpg``.

Search order (run on this PC; Guangzhou ECS often cannot reach Open Library):

  1. Douban subject suggest for Chinese titles
  2. Google Books
  3. Open Library when the title has a real English phrase

A hit must match the title (and volume, when the title has one) and pass the
same pictorial filter as reading covers: size, aspect, not a blank cloth.

Misses call DashScope Wanxiang for a text-free jacket. Pillow then stamps the
real title with a CJK font, because the image model garbles Chinese. The key
is read from ``services/api/.env`` on this machine or on the ECS host. It is
never printed or written to git.

  python tools/syllabus/seed_wordbook_covers.py --search
  python tools/syllabus/seed_wordbook_covers.py --ai --limit 40
  python tools/syllabus/seed_wordbook_covers.py --publish

Resume is safe: books that already have a JPEG are skipped.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import re
import ssl
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SYLLABUS_DIR = REPO / "services" / "api" / "data" / "syllabus"
REGISTRY_PATH = SYLLABUS_DIR / "_covers" / "registry.json"
IMAGE_DIR = REPO / ".tmp" / "wordbook_covers"
PUBLIC_BASE = "https://acquireenglish.curlhairai.com"
ENV_CANDIDATES = (
    REPO / "services" / "api" / ".env",
    Path("/opt/acquireenglish/services/api/.env"),
)

USER_AGENT = "AcquireEnglish-WordBookCovers/1.0"
TITLE_PAREN = re.compile(r"[\(（][^\)）]*[\)）]")
CJK = re.compile(r"[\u4e00-\u9fff]")
LATIN_PHRASE = re.compile(
    r"[A-Za-z][A-Za-z0-9'.-]{2,}(?:\s+[A-Za-z][A-Za-z0-9'.-]{1,})*"
)
ACRONYM = {
    "ielts",
    "toefl",
    "toeic",
    "gre",
    "gmat",
    "ket",
    "pet",
    "fce",
    "cae",
    "cpe",
    "cet",
    "cet4",
    "cet6",
    "pep",
    "nce",
    "sat",
    "act",
}
STRIP_WORDS = re.compile(
    r"(词汇表|词汇|词表|单词书|单词|核心词|巧记速练|大纲|速记|必备)"
)
VOL_GRADE = re.compile(r"(\d+|[一二三四五六七八九十]+)\s*年级")
VOL_BOOK = re.compile(r"第\s*(\d+|[一二三四五六七八九十]+)\s*[册课]")
VOL_EN = re.compile(r"(?:book|grade|level)\s*(\d+|[a-z])", re.I)
REJECT_TITLE = re.compile(
    r"sparknotes|cliffsnotes|study guide|workbook|summary|coloring|cookbook|"
    r"answer key|答案|"
    r"辅导|练习|习题|试卷|快乐练|讲练|同步练|教师用书|教学参考",
    re.I,
)

_SSL = ssl.create_default_context()
_SSL.check_hostname = False
_SSL.verify_mode = ssl.CERT_NONE

_registry_lock = threading.Lock()
_host_lock = threading.Lock()
_host_next: dict[str, float] = {}

PALETTE = (
    "深海军蓝",
    "勃艮第红",
    "森林绿",
    "芥末黄",
    "墨蓝",
    "暖棕",
    "青绿",
    "酒红",
)
PALETTE_RGB = (
    (18, 42, 84),
    (110, 28, 42),
    (22, 72, 52),
    (120, 84, 18),
    (16, 32, 64),
    (92, 58, 32),
    (16, 92, 88),
    (120, 24, 48),
)


def load_dotenv() -> None:
    """Fill missing env vars from the API env file. Never prints values."""
    for path in ENV_CANDIDATES:
        if not path.is_file():
            continue
        try:
            lines = path.read_text(encoding="utf-8").splitlines()
        except OSError:
            continue
        for line in lines:
            text = line.strip()
            if not text or text.startswith("#") or "=" not in text:
                continue
            key, value = text.split("=", 1)
            key = key.strip()
            value = value.strip().strip('"').strip("'")
            if key and key not in os.environ:
                os.environ[key] = value
        return


def safe_cover_name(book_id: str) -> str:
    text = re.sub(r"[^A-Za-z0-9_-]+", "_", (book_id or "").strip()).strip("_")
    return (text or "book")[:80]


def relative_for(book_id: str) -> str:
    return f"wordbook-covers/{safe_cover_name(book_id)}.jpg"


def public_cover_url(book_id: str) -> str:
    return f"{PUBLIC_BASE}/media/misc/{relative_for(book_id)}"


def http_json(url: str, timeout: float = 12, headers: dict | None = None) -> object:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
            **(headers or {}),
        },
    )
    with urllib.request.urlopen(req, timeout=timeout, context=_SSL) as resp:
        return json.loads(resp.read().decode("utf-8", "replace"))


def http_bytes(url: str, timeout: float = 15, headers: dict | None = None) -> bytes:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "image/*,*/*",
            **(headers or {}),
        },
    )
    with urllib.request.urlopen(req, timeout=timeout, context=_SSL) as resp:
        data = resp.read()
    if len(data) > 8_000_000:
        raise ValueError("image too large")
    return data


def polite(host: str, gap: float = 0.25) -> None:
    with _host_lock:
        now = time.monotonic()
        wait = _host_next.get(host, 0.0) - now
        _host_next[host] = max(now, _host_next.get(host, 0.0)) + gap
    if wait > 0:
        time.sleep(wait)


def _unescape(raw: str) -> str:
    try:
        return json.loads(f'"{raw}"')
    except json.JSONDecodeError:
        return raw


def peek_book(path: Path) -> dict | None:
    if path.name.startswith("_"):
        return None
    try:
        with path.open("rb") as handle:
            blob = handle.read(4096)
    except OSError:
        return None
    text = blob.decode("utf-8", "ignore")
    if not text.lstrip().startswith("{"):
        return None

    def grab(key: str) -> str:
        match = re.search(rf'"{key}"\s*:\s*"((?:\\.|[^"\\])*)"', text)
        return _unescape(match.group(1)).strip() if match else ""

    book_id = grab("id") or path.stem
    title = grab("title") or book_id
    if not book_id or not title:
        return None
    if '"words"' not in text and path.stat().st_size < 80:
        return None
    return {
        "id": book_id,
        "title": title,
        "examTag": grab("examTag"),
        "kind": grab("kind") or "word",
    }


def list_books(meta_path: str = "") -> list[dict]:
    if meta_path:
        raw = json.loads(Path(meta_path).read_text(encoding="utf-8"))
        rows = raw.get("books") if isinstance(raw, dict) else raw
        if not isinstance(rows, list):
            return []
        books = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            book_id = str(row.get("id") or "").strip()
            title = str(row.get("title") or "").strip()
            if book_id and title:
                books.append(
                    {
                        "id": book_id,
                        "title": title,
                        "examTag": str(row.get("examTag") or "").strip(),
                        "kind": str(row.get("kind") or "word").strip(),
                    }
                )
        return books
    books = []
    for path in sorted(SYLLABUS_DIR.glob("*.json")):
        meta = peek_book(path)
        if meta:
            books.append(meta)
    return books


def normalize_title(title: str) -> str:
    text = TITLE_PAREN.sub(" ", title or "")
    text = (
        text.replace("\u2019", "'")
        .replace("\u2018", "'")
        .replace("\u02bc", "'")
    )
    text = STRIP_WORDS.sub(" ", text)
    text = re.sub(r"\s+", " ", text).strip(" -–—")
    return text


_CN_DIGIT = {"零": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9}


def _cn_int(text: str) -> str | None:
    if not text:
        return None
    if text == "十":
        return "10"
    if text.startswith("十") and len(text) == 2:
        ones = _CN_DIGIT.get(text[1])
        return str(10 + ones) if ones is not None else None
    if "十" in text:
        high, _, low = text.partition("十")
        tens = _CN_DIGIT.get(high, 1)
        ones = _CN_DIGIT.get(low, 0) if low else 0
        if high and high not in _CN_DIGIT:
            return None
        return str(tens * 10 + ones)
    value = _CN_DIGIT.get(text)
    return str(value) if value is not None else None


def volume_numbers(title: str) -> set[str]:
    """Volume digits. Parenthetical edition numbers (第2版) do not count,
    unless the only number lives in parentheses, as in 新概念英语(1).
    Chinese 第一册 / 第二本 count as 1 / 2.
    """
    head = re.split(r"\s*[/／]", title or "")[0]
    all_nums = set(re.findall(r"\d+", head))
    paren_nums: set[str] = set()
    for match in TITLE_PAREN.finditer(head):
        paren_nums.update(re.findall(r"\d+", match.group(0)))
    outside = all_nums - paren_nums
    for match in re.finditer(r"第([一二三四五六七八九十]+)[册本]", head):
        parsed = _cn_int(match.group(1))
        if parsed:
            outside.add(parsed)
    for match in re.finditer(r"(?<!第)([一二三四五六七八九十]+)册", head):
        parsed = _cn_int(match.group(1))
        if parsed:
            outside.add(parsed)
    return outside or all_nums


def new_concept_query(title: str) -> str:
    """English search alias for 新概念英语, including the volume."""
    if "新概念" not in (title or ""):
        return ""
    nums = sorted(volume_numbers(title), key=lambda item: int(item) if item.isdigit() else 99)
    vol = nums[0] if nums else ""
    ab = re.search(r"(\d+)\s*([ABab])", title or "")
    suffix = ""
    if ab:
        vol = ab.group(1)
        suffix = ab.group(2).upper()
    else:
        letter = re.search(r"入门级\s*([ABab])", title or "")
        if letter:
            suffix = letter.group(1).upper()
    level = f"{vol}{suffix}".strip()
    if "青少" in title:
        return f"New Concept English Junior {level}".strip()
    return f"New Concept English {level}".strip()


_NCE_SUBTITLE = (
    ("first things first", "1"),
    ("practice and progress", "2"),
    ("developing skills", "3"),
    ("fluency in english", "4"),
)


def nce_volume_numbers(title: str) -> set[str]:
    nums = set(volume_numbers(title))
    low = (title or "").lower()
    for phrase, number in _NCE_SUBTITLE:
        if phrase in low:
            nums.add(number)
    return nums


def nce_match(wanted: str, hit: str) -> bool | None:
    """None when this is not a New Concept title. Otherwise a strict volume match."""
    wanted_l = (wanted or "").lower()
    hit_l = (hit or "").lower()
    if "新概念" not in wanted and "new concept" not in wanted_l:
        return None
    hit_is_nce = (
        "新概念" in hit
        or "new concept" in hit_l
        or any(phrase in hit_l for phrase, _number in _NCE_SUBTITLE)
    )
    if not hit_is_nce:
        return False
    nums_w = nce_volume_numbers(wanted)
    nums_h = nce_volume_numbers(hit)
    if nums_w and not nums_w.issubset(nums_h):
        return False
    ab = re.search(r"(\d+)\s*([ABab])", wanted or "")
    if ab and not re.search(rf"{ab.group(1)}\s*{ab.group(2)}", hit or "", re.I):
        return False
    letter = re.search(r"入门级\s*([ABab])", wanted or "")
    if letter and not re.search(rf"入门级\s*{letter.group(1)}", hit or "", re.I):
        if not re.search(rf"\b{letter.group(1)}\b", hit or "", re.I):
            return False
    junior_w = "青少" in wanted or "junior" in wanted_l or "young" in wanted_l
    junior_h = "青少" in hit or "junior" in hit_l or "young" in hit_l
    if junior_w != junior_h:
        return False
    return True


def volume_signature(title: str) -> tuple[str, ...]:
    parts: list[str] = []
    for match in VOL_GRADE.finditer(title):
        parts.append("g" + match.group(1))
    for match in VOL_BOOK.finditer(title):
        parts.append("v" + match.group(1))
    for match in VOL_EN.finditer(title):
        parts.append("b" + match.group(1).lower())
    if re.search(r"上册|年级上|(?<=册)上|上$", title):
        parts.append("up")
    if re.search(r"下册|年级下|(?<=册)下|下$", title):
        parts.append("down")
    return tuple(parts)


def titles_compatible(wanted: str, hit: str) -> bool:
    if REJECT_TITLE.search(hit or ""):
        return False
    nce = nce_match(wanted, hit)
    if nce is not None:
        return nce
    left = normalize_title(wanted)
    right = normalize_title(hit)
    if len(left) < 2 or len(right) < 2:
        return False
    left_key = re.sub(r"\s+", "", left).lower()
    right_key = re.sub(r"\s+", "", right).lower()
    if left_key != right_key:
        def cjk_core(text: str) -> str:
            # Drop Douban subtitles after a slash; keep the main title.
            head = re.split(r"\s*[/／]", text)[0]
            head = re.split(r"[—–]{2,}", head)[0]
            return re.sub(r"[^\u4e00-\u9fff]", "", head)

        cjk_left = cjk_core(left)
        cjk_right = cjk_core(right)
        cjk_ok = False
        if len(cjk_left) >= 4 and len(cjk_right) >= 4:
            if cjk_left == cjk_right:
                cjk_ok = True
            elif cjk_left in cjk_right or cjk_right in cjk_left:
                short, long = sorted((cjk_left, cjk_right), key=len)
                # "高考核心" must not adopt "高考核心考点透析化学".
                cjk_ok = len(short) / len(long) >= 0.82
                if cjk_ok:
                    # Stripping 词汇/必备 must not glue a companion onto a different book.
                    raw_left = re.sub(r"[^\u4e00-\u9fff]", "", TITLE_PAREN.sub("", wanted or ""))
                    raw_right = re.sub(
                        r"[^\u4e00-\u9fff]",
                        "",
                        TITLE_PAREN.sub("", re.split(r"\s*[/／]", hit or "")[0]),
                    )
                    if raw_left and raw_right:
                        cjk_ok = min(len(raw_left), len(raw_right)) / max(len(raw_left), len(raw_right)) >= 0.82
        if not cjk_ok:
            phrase = _latin_query(wanted) or ("" if CJK.search(wanted) else left)
            phrase_key = re.sub(r"\s+", "", phrase).lower()
            phrase_words = [part for part in phrase.split() if part]
            if not phrase_key or phrase_key not in right_key:
                return False
            # "Magic" must not hit "Wild Magic", and "Python" must not hit a different Chinese book.
            if len(phrase_words) < 2 and len(phrase_key) < 12:
                hit_words = [part.lower() for part in re.findall(r"[A-Za-z0-9']+", right)]
                if hit_words != [phrase_key] or (cjk_right and cjk_right != cjk_left):
                    return False
            elif min(len(phrase_key), len(right_key)) / max(len(phrase_key), len(right_key)) < 0.55:
                return False
    nums_w = volume_numbers(wanted)
    nums_h = volume_numbers(hit)
    # "Book 12" must not take a cover titled only "Wordly Wise 3000".
    if nums_w and not nums_w.issubset(nums_h):
        return False
    want_vol = volume_signature(wanted)
    hit_vol = volume_signature(hit)
    if want_vol and want_vol != hit_vol:
        return False
    return True


def _latin_query(title: str) -> str:
    phrases = []
    for match in LATIN_PHRASE.finditer(title or ""):
        phrase = re.sub(r"\s+", " ", match.group(0)).strip()
        tokens = [part for part in phrase.split() if part.lower() not in ACRONYM]
        if not tokens:
            continue
        kept = " ".join(tokens)
        if len(kept) >= 4:
            phrases.append(kept)
    if not phrases:
        return ""
    phrases.sort(key=len, reverse=True)
    return phrases[0]


def pictorial_score(data: bytes) -> tuple[float, dict]:
    """Reject blank cloth and tiny thumbs. Higher means more artwork."""
    try:
        from PIL import Image, ImageStat
    except ImportError:
        return -1.0, {"reason": "no_pillow"}
    try:
        image = Image.open(io.BytesIO(data)).convert("RGB")
    except Exception as exc:  # noqa: BLE001
        return -1.0, {"reason": f"decode:{exc}"[:80]}
    width, height = image.size
    if width < 180 or height < 240:
        return -1.0, {"reason": "small", "w": width, "h": height}
    aspect = width / height
    if aspect < 0.45 or aspect > 0.95:
        return -1.0, {"reason": "aspect", "aspect": round(aspect, 2)}

    def region_std(box: tuple[int, int, int, int]) -> float:
        stat = ImageStat.Stat(image.crop(box))
        return sum(stat.stddev) / 3

    left = region_std((0, 0, width // 3, height))
    mid = region_std((width // 3, 0, 2 * width // 3, height))
    right = region_std((2 * width // 3, 0, width, height))
    detail = min(left, mid, right)
    flat_side = min(left, right)
    mean_std = (left + mid + right) / 3
    meta = {
        "w": width,
        "h": height,
        "std": round(mean_std, 1),
        "detail": round(detail, 1),
        "bytes": len(data),
    }
    if mean_std < 22 or flat_side < 14 or detail < 12:
        return -1.0, {**meta, "reason": "flat"}
    score = detail * 1.5 + mean_std + min(len(data) / 2500, 36)
    if flat_side < 22:
        score -= 12
    return score, meta


def to_jpeg(data: bytes) -> bytes:
    from PIL import Image

    image = Image.open(io.BytesIO(data)).convert("RGB")
    image.thumbnail((1200, 1700), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    image.save(buf, format="JPEG", quality=86, optimize=True)
    out = buf.getvalue()
    if len(out) < 4_000:
        raise ValueError("encoded cover too small")
    return out


def _upgrade_google(url: str) -> str:
    text = url.replace("http://", "https://")
    text = re.sub(r"zoom=\d+", "zoom=2", text)
    if "zoom=" not in text:
        text += ("&" if "?" in text else "?") + "zoom=2"
    return text


def _upgrade_douban(url: str) -> str:
    return (
        url.replace("/view/subject/s/", "/view/subject/l/")
        .replace("/view/subject/m/", "/view/subject/l/")
        .replace("http://", "https://")
    )


def search_douban(title: str) -> list[tuple[str, str]]:
    query = normalize_title(title) or title
    polite("book.douban.com", 0.35)
    url = "https://book.douban.com/j/subject_suggest?" + urllib.parse.urlencode(
        {"q": query}
    )
    try:
        payload = http_json(
            url, headers={"Referer": "https://book.douban.com/"}
        )
    except Exception:
        return []
    if not isinstance(payload, list):
        return []
    hits: list[tuple[str, str]] = []
    for row in payload:
        if not isinstance(row, dict):
            continue
        hit_title = str(row.get("title") or "")
        pic = str(row.get("pic") or row.get("img") or "").strip()
        if not pic or not titles_compatible(title, hit_title):
            continue
        hits.append((hit_title, _upgrade_douban(pic)))
    return hits


def search_google(title: str) -> list[tuple[str, str]]:
    query = normalize_title(title) or title
    polite("www.googleapis.com", 0.3)
    url = "https://www.googleapis.com/books/v1/volumes?" + urllib.parse.urlencode(
        {"q": f'intitle:"{query}"', "maxResults": 5, "printType": "books"}
    )
    try:
        payload = http_json(url)
    except Exception:
        return []
    items = payload.get("items") if isinstance(payload, dict) else None
    if not isinstance(items, list):
        return []
    hits: list[tuple[str, str]] = []
    for row in items:
        if not isinstance(row, dict):
            continue
        info = row.get("volumeInfo") if isinstance(row.get("volumeInfo"), dict) else {}
        hit_title = str(info.get("title") or "")
        if not titles_compatible(title, hit_title):
            continue
        links = info.get("imageLinks") if isinstance(info.get("imageLinks"), dict) else {}
        raw = ""
        for key in ("extraLarge", "large", "medium", "thumbnail", "smallThumbnail"):
            raw = str(links.get(key) or "").strip()
            if raw:
                break
        if raw:
            hits.append((hit_title, _upgrade_google(raw)))
    return hits


def search_openlibrary(title: str) -> list[tuple[str, str]]:
    query = _latin_query(title) or ""
    if not query:
        # English-only titles can be searched whole.
        if CJK.search(title):
            return []
        query = normalize_title(title)
    if len(query) < 4:
        return []
    # One short token ("Magic", "Side") collides with unrelated books.
    if len(query.split()) < 2 and len(query) < 12:
        return []
    polite("openlibrary.org", 0.35)
    url = "https://openlibrary.org/search.json?" + urllib.parse.urlencode(
        {
            "title": query,
            "fields": "key,title,cover_i,edition_count",
            "limit": 6,
        }
    )
    try:
        payload = http_json(url)
    except Exception:
        return []
    docs = payload.get("docs") if isinstance(payload, dict) else None
    if not isinstance(docs, list):
        return []
    hits: list[tuple[str, str]] = []
    for doc in docs:
        if not isinstance(doc, dict):
            continue
        hit_title = str(doc.get("title") or "")
        cover_i = doc.get("cover_i")
        if not cover_i:
            continue
        matched = titles_compatible(title, hit_title)
        if not matched and query and titles_compatible(query, hit_title):
            src_nums = volume_numbers(title)
            hit_nums = volume_numbers(hit_title)
            if src_nums and not src_nums.issubset(hit_nums):
                continue
            matched = True
        if not matched:
            continue
        hits.append(
            (
                hit_title,
                f"https://covers.openlibrary.org/b/id/{int(cover_i)}-L.jpg?default=false",
            )
        )
    return hits


def choose_searched(book: dict) -> tuple[bytes, dict] | None:
    title = book["title"]
    alias = new_concept_query(title)
    queries = [title]
    if alias and alias != title:
        queries.append(alias)
    plan: list[tuple[str, object, dict]] = []
    if CJK.search(title):
        plan.append(("douban", search_douban, {"Referer": "https://book.douban.com/"}))
        plan.append(("google", search_google, {}))
        if _latin_query(title) or alias:
            plan.append(("openlibrary", search_openlibrary, {}))
    else:
        plan.append(("openlibrary", search_openlibrary, {}))
        plan.append(("google", search_google, {}))
        plan.append(("douban", search_douban, {"Referer": "https://book.douban.com/"}))
    best: tuple[float, bytes, dict] | None = None
    for source, finder, headers in plan:
        for query in queries:
            try:
                hits = finder(query)  # type: ignore[operator]
            except Exception:
                continue
            for hit_title, url in hits[:3]:
                try:
                    polite(urllib.parse.urlparse(url).netloc or source, 0.15)
                    raw = http_bytes(url, headers=headers or None)
                except Exception:
                    continue
                score, meta = pictorial_score(raw)
                if score < 0:
                    continue
                if best is None or score > best[0]:
                    best = (
                        score,
                        raw,
                        {
                            "source": source,
                            "hit_title": hit_title,
                            "score": round(score, 1),
                            **meta,
                        },
                    )
            if best is not None and best[0] >= 70:
                break
        if best is not None and best[0] >= 70:
            break
    if best is None:
        return None
    _score, raw, meta = best
    try:
        jpeg = to_jpeg(raw)
    except Exception:
        return None
    return jpeg, meta


def ai_prompt(book: dict) -> str:
    color = PALETTE[int(hashlib.sha1(book["id"].encode()).hexdigest(), 16) % len(PALETTE)]
    return (
        "一张原创竖版书籍封面背景，比例接近 3:4。"
        f"主色为{color}，布纹或简洁几何色块，有书脊高光，现代教育出版社风格。"
        "画面里不要出现任何文字、字母、数字、汉字、标点、二维码、条形码、商标、水印或人脸。"
        "下半部分保持干净的纯色块，方便后期印上书名。"
    )


def _cover_font(size: int):
    from PIL import ImageFont

    candidates: list[Path] = []
    env_font = (os.environ.get("WORDBOOK_COVER_FONT") or "").strip()
    if env_font:
        candidates.append(Path(env_font))
    candidates.extend(
        [
            Path(r"C:\Windows\Fonts\msyhbd.ttc"),
            Path(r"C:\Windows\Fonts\msyh.ttc"),
            Path("/usr/share/fonts/truetype/wqy/wqy-microhei.ttc"),
            Path("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"),
        ]
    )
    for path in candidates:
        if path.is_file():
            return ImageFont.truetype(str(path), size=size)
    raise RuntimeError("cjk_font_missing")


def _wrap_title(draw, text: str, font, max_width: int) -> list[str]:
    lines: list[str] = []
    current = ""
    for char in text:
        trial = current + char
        if draw.textlength(trial, font=font) <= max_width or not current:
            current = trial
        else:
            lines.append(current)
            current = char
    if current:
        lines.append(current)
    return lines


def stamp_title(raw_jpeg: bytes, book: dict) -> bytes:
    """Keep a strip of the generated art and paint the real title on a solid panel.

    Diffusion models garble Chinese and often add a QR code, so the lower
    two-thirds of the jacket is drawn here, not taken from the model.
    """
    from PIL import Image, ImageDraw, ImageFilter

    source = Image.open(io.BytesIO(raw_jpeg)).convert("RGB")
    width, height = source.size
    color_index = int(hashlib.sha1(book["id"].encode()).hexdigest(), 16) % len(PALETTE_RGB)
    panel = PALETTE_RGB[color_index]
    banner_height = max(72, int(height * 0.22))
    banner = source.crop((0, 0, width, banner_height)).filter(
        ImageFilter.GaussianBlur(radius=max(22, width // 10))
    )
    canvas = Image.new("RGB", (width, height), panel)
    canvas.paste(banner, (0, 0))
    draw = ImageDraw.Draw(canvas)
    draw.rectangle(
        (0, banner_height, width, banner_height + max(4, height // 160)),
        fill=(244, 196, 72),
    )
    title = re.sub(r"\s+", " ", str(book.get("title") or "")).strip() or book["id"]
    tag = str(book.get("examTag") or "").strip()
    margin = max(24, int(width * 0.08))
    max_width = width - margin * 2
    size = max(42, int(width * 0.092))
    font = _cover_font(size)
    lines = _wrap_title(draw, title, font, max_width)
    while len(lines) > 4 and size > 30:
        size = max(30, int(size * 0.86))
        font = _cover_font(size)
        lines = _wrap_title(draw, title, font, max_width)
    lines = lines[:4]
    line_height = int(size * 1.28)
    tag_font = None
    tag_gap = 0
    if tag and len(tag) <= 18:
        tag_font = _cover_font(max(20, int(size * 0.36)))
        tag_gap = int(size * 0.72)
    block = line_height * len(lines) + tag_gap
    usable_top = banner_height + max(8, height // 80)
    y = usable_top + max(12, (height - usable_top - block) // 2)
    if tag_font is not None:
        tag_width = draw.textlength(tag, font=tag_font)
        draw.text(((width - tag_width) / 2, y), tag, font=tag_font, fill=(244, 196, 72))
        y += tag_gap
    for line in lines:
        line_width = draw.textlength(line, font=font)
        draw.text(((width - line_width) / 2, y), line, font=font, fill=(255, 255, 255))
        y += line_height
    buffer = io.BytesIO()
    canvas.save(buffer, format="JPEG", quality=86, optimize=True)
    return buffer.getvalue()


def _dashscope_post(url: str, body: dict, api_key: str, async_task: bool) -> dict:
    data = json.dumps(body).encode("utf-8")
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
        "User-Agent": USER_AGENT,
    }
    if async_task:
        headers["X-DashScope-Async"] = "enable"
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=60, context=_SSL) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _dashscope_get(url: str, api_key: str) -> dict:
    req = urllib.request.Request(
        url,
        headers={"Authorization": f"Bearer {api_key}", "User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=40, context=_SSL) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _submit_wanx(body: dict, api_key: str) -> dict:
    delay = 8.0
    last_detail = ""
    for _attempt in range(6):
        try:
            return _dashscope_post(
                "https://dashscope.aliyuncs.com/api/v1/services/aigc/text2image/image-synthesis",
                body,
                api_key,
                async_task=True,
            )
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:300]
            last_detail = detail
            if "Arrearage" in detail or "overdue-payment" in detail:
                raise RuntimeError("wanx_billing_stopped") from exc
            if exc.code == 429 or "Throttling" in detail or "RateQuota" in detail:
                time.sleep(delay)
                delay = min(delay * 2, 45)
                continue
            if "prompt_extend" in detail:
                body["parameters"].pop("prompt_extend", None)
                continue
            raise RuntimeError(f"wanx_http_{exc.code}:{detail}") from exc
    raise RuntimeError(f"wanx_rate_limit:{last_detail[:180]}")


def generate_ai(book: dict, api_key: str) -> bytes:
    model = (os.environ.get("WORDBOOK_COVER_IMAGE_MODEL") or "wanx2.1-t2i-turbo").strip()
    prompt = ai_prompt(book)
    body = {
        "model": model,
        "input": {
            "prompt": prompt,
            "negative_prompt": (
                "text, letters, words, chinese characters, numbers, watermark, "
                "logo, qr code, barcode, signature, caption, face"
            ),
        },
        "parameters": {"size": "720*1280", "n": 1, "prompt_extend": False},
    }
    try:
        created = _submit_wanx(body, api_key)
    except RuntimeError:
        raise
    task_id = str((created.get("output") or {}).get("task_id") or "")
    if not task_id:
        message = str(created.get("message") or created)[:240]
        raise RuntimeError(f"wanx_submit_failed:{message}")
    image_url = ""
    for _ in range(40):
        time.sleep(1.5)
        polled = _dashscope_get(
            f"https://dashscope.aliyuncs.com/api/v1/tasks/{task_id}", api_key
        )
        output = polled.get("output") if isinstance(polled, dict) else None
        status = str((output or {}).get("task_status") or "")
        if status == "SUCCEEDED":
            results = (output or {}).get("results") or []
            if results and isinstance(results[0], dict):
                image_url = str(results[0].get("url") or "")
            break
        if status in {"FAILED", "CANCELED", "UNKNOWN"}:
            message = str((output or {}).get("message") or polled)[:240]
            raise RuntimeError(f"wanx_{status}:{message}")
    if not image_url:
        raise RuntimeError("wanx_timeout")
    return stamp_title(to_jpeg(http_bytes(image_url)), book)


def load_registry() -> dict[str, dict]:
    if not REGISTRY_PATH.is_file():
        return {}
    try:
        raw = json.loads(REGISTRY_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    items = raw.get("items") if isinstance(raw, dict) else None
    if not isinstance(items, dict):
        return {}
    return {str(key): value for key, value in items.items() if isinstance(value, dict)}


def save_registry(items: dict[str, dict]) -> None:
    REGISTRY_PATH.parent.mkdir(parents=True, exist_ok=True)
    payload = {"version": 1, "namespace": "misc", "prefix": "wordbook-covers", "items": items}
    tmp = REGISTRY_PATH.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(REGISTRY_PATH)


def image_path(book_id: str) -> Path:
    return IMAGE_DIR / f"{safe_cover_name(book_id)}.jpg"


def remember(book: dict, jpeg: bytes, meta: dict) -> None:
    IMAGE_DIR.mkdir(parents=True, exist_ok=True)
    dest = image_path(book["id"])
    dest.write_bytes(jpeg)
    entry = {
        "relative": relative_for(book["id"]),
        "coverUrl": public_cover_url(book["id"]),
        "source": meta.get("source") or "search",
        "title": book["title"],
        "examTag": book.get("examTag") or "",
        "bytes": len(jpeg),
        "updated": time.time(),
    }
    for key in ("hit_title", "score", "w", "h"):
        if key in meta:
            entry[key] = meta[key]
    with _registry_lock:
        items = load_registry()
        items[book["id"]] = entry
        save_registry(items)


def already_ready(book_id: str, items: dict[str, dict]) -> bool:
    entry = items.get(book_id) or {}
    if not str(entry.get("coverUrl") or "").strip():
        return False
    path = image_path(book_id)
    return path.is_file() and path.stat().st_size > 4_000


def already_attempted(book_id: str, items: dict[str, dict]) -> bool:
    """Skip books already searched or generated so the next --limit batch moves on."""
    if already_ready(book_id, items):
        return True
    source = str((items.get(book_id) or {}).get("source") or "")
    return source in {"miss", "error", "ai", "douban", "google", "openlibrary"}


def mark_attempt(book: dict, source: str) -> None:
    with _registry_lock:
        items = load_registry()
        if already_ready(book["id"], items):
            return
        current = items.get(book["id"]) or {}
        if str(current.get("coverUrl") or "").strip():
            return
        items[book["id"]] = {
            "relative": "",
            "coverUrl": "",
            "source": source,
            "title": book["title"],
            "examTag": book.get("examTag") or "",
            "updated": time.time(),
        }
        save_registry(items)


def select_books(books: list[dict], args: argparse.Namespace) -> list[dict]:
    chosen = books
    if args.ids:
        wanted = {part.strip() for part in args.ids.split(",") if part.strip()}
        chosen = [book for book in chosen if book["id"] in wanted]
    if args.representative:
        first_party = [book for book in chosen if not book["id"].startswith("lilinji_")]
        seen_tags: set[str] = set()
        samples = []
        for book in chosen:
            if not book["id"].startswith("lilinji_"):
                continue
            tag = book.get("examTag") or ""
            if tag in seen_tags:
                continue
            seen_tags.add(tag)
            samples.append(book)
        chosen = first_party + samples
    if args.offset:
        chosen = chosen[args.offset :]
    if args.limit:
        chosen = chosen[: args.limit]
    return chosen


def run_search(books: list[dict]) -> dict[str, int]:
    items = load_registry()
    pending = [book for book in books if not already_attempted(book["id"], items)]
    stats = {"ready": len(books) - len(pending), "found": 0, "miss": 0, "error": 0}
    title_hits: dict[str, tuple[bytes, dict] | None] = {}
    lock = threading.Lock()

    def one(book: dict) -> str:
        print("start", book["id"], book["title"], flush=True)
        key = normalize_title(book["title"]).lower()
        with lock:
            cached = title_hits.get(key, "missing")
        if cached != "missing":
            if cached is None:
                mark_attempt(book, "miss")
                print("miss", book["title"], flush=True)
                return "miss"
            jpeg, meta = cached
            remember(book, jpeg, {**meta, "reused": True})
            print("ok", "reused", book["title"], flush=True)
            return "found"
        try:
            chosen = choose_searched(book)
        except Exception as exc:  # noqa: BLE001
            mark_attempt(book, "error")
            print("search-error", book["id"], book["title"], str(exc)[:160], flush=True)
            return "error"
        with lock:
            title_hits[key] = chosen
        if chosen is None:
            mark_attempt(book, "miss")
            print("miss", book["title"], flush=True)
            return "miss"
        jpeg, meta = chosen
        remember(book, jpeg, meta)
        print("ok", meta.get("source"), book["title"], meta.get("score"), meta.get("w"), flush=True)
        return "found"

    workers = 4
    with ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(one, book) for book in pending]
        for future in as_completed(futures):
            result = future.result()
            stats[result] = stats.get(result, 0) + 1
    return stats


def run_ai(books: list[dict], force: bool = False) -> dict[str, int]:
    load_dotenv()
    api_key = (os.environ.get("DASHSCOPE_API_KEY") or "").strip()
    if not api_key:
        print("ai-skipped: DASHSCOPE_API_KEY missing")
        return {"found": 0, "error": 0, "skipped": len(books)}
    items = load_registry()
    allowed = {"miss", "error", "ai"} if force else {"miss", "error"}
    pending = []
    for book in books:
        source = str((items.get(book["id"]) or {}).get("source") or "")
        if source not in allowed:
            continue
        if not force and already_ready(book["id"], items):
            continue
        pending.append(book)
    stats = {"found": 0, "error": 0, "skipped": len(books) - len(pending)}

    def one(book: dict) -> str:
        print("ai-start", book["id"], book["title"], flush=True)
        try:
            jpeg = generate_ai(book, api_key)
        except Exception as exc:  # noqa: BLE001
            message = str(exc)
            if "wanx_billing_stopped" in message:
                print("ai-billing-stopped", book["id"], book["title"], flush=True)
                return "billing"
            mark_attempt(book, "error")
            print("ai-error", book["id"], book["title"], message[:200], flush=True)
            return "error"
        remember(book, jpeg, {"source": "ai", "score": 0})
        print("ai", book["title"], len(jpeg), flush=True)
        return "found"

    with ThreadPoolExecutor(max_workers=1) as pool:
        futures = [pool.submit(one, book) for book in pending]
        for future in as_completed(futures):
            result = future.result()
            stats[result] = stats.get(result, 0) + 1
            if result == "billing":
                for waiting in futures:
                    waiting.cancel()
                break
    return stats


def publish(host: str) -> None:
    """Upload JPEGs to OSS when configured, and to the ECS media cache."""
    load_dotenv()
    items = load_registry()
    files = sorted(IMAGE_DIR.glob("*.jpg"))
    if not files:
        print("publish: no images")
        return
    api_root = REPO / "services" / "api"
    sys.path.insert(0, str(api_root))
    previous = os.getcwd()
    os.chdir(api_root)
    uploaded = 0
    try:
        from app.services.content_media import public_url
        from app.services.oss_storage import oss_configured, persist_bytes

        if oss_configured():
            for path in files:
                rel = f"misc/wordbook-covers/{path.name}"
                data = path.read_bytes()
                persist_bytes(
                    rel,
                    data,
                    local_path=api_root / "media" / "misc" / "wordbook-covers" / path.name,
                    content_type="image/jpeg",
                )
                book_id = path.stem
                # Registry keys are book ids; filenames match safe ids.
                for key, entry in items.items():
                    if safe_cover_name(key) == path.stem and isinstance(entry, dict):
                        signed = public_url("misc", f"wordbook-covers/{path.name}")
                        # Signed OSS URLs expire and embed credentials. Keep the
                        # stable media URL in the registry; catalog rebuilds playback.
                        if "x-oss-credential" in signed or "x-oss-signature" in signed:
                            signed = public_cover_url(key)
                        entry["coverUrl"] = signed
                        entry["relative"] = f"wordbook-covers/{path.name}"
                        book_id = key
                del book_id
                uploaded += 1
                if uploaded % 25 == 0:
                    print("oss", uploaded)
            save_registry(items)
            print("oss-uploaded", uploaded)
        else:
            print("oss-not-configured; will copy via ssh only")
    finally:
        os.chdir(previous)

    if not host:
        return
    import subprocess

    remote_media = "/opt/acquireenglish/services/api/media/misc/wordbook-covers"
    remote_reg = "/opt/acquireenglish/services/api/data/syllabus/_covers"
    subprocess.run(["ssh", host, f"mkdir -p {remote_media} {remote_reg}"], check=False)
    # Batch scp in chunks so one failure does not drop the rest.
    chunk: list[str] = []
    for path in files:
        chunk.append(str(path))
        if len(chunk) >= 40:
            subprocess.run(["scp", *chunk, f"{host}:{remote_media}/"], check=False)
            chunk = []
    if chunk:
        subprocess.run(["scp", *chunk, f"{host}:{remote_media}/"], check=False)
    subprocess.run(
        ["scp", str(REGISTRY_PATH), f"{host}:{remote_reg}/registry.json"],
        check=False,
    )
    print("ecs-copied", len(files))


def main() -> int:
    global REGISTRY_PATH, IMAGE_DIR
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--search", action="store_true")
    parser.add_argument("--ai", action="store_true")
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--representative", action="store_true")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--offset", type=int, default=0)
    parser.add_argument("--ids", default="")
    parser.add_argument("--meta", default="", help="JSON list of {id,title,examTag} instead of syllabus files")
    parser.add_argument("--registry", default="", help="Override the cover registry path")
    parser.add_argument("--image-dir", default="", help="Override the JPEG output directory")
    parser.add_argument(
        "--force-ai",
        action="store_true",
        help="Regenerate AI covers, including ones already stamped",
    )
    parser.add_argument("--host", default="acquireenglish")
    parser.add_argument(
        "--log",
        default="",
        help="Append progress here as well as stdout. Empty uses the image dir progress.log. Do not shell-redirect that path.",
    )
    args = parser.parse_args()
    if args.registry:
        REGISTRY_PATH = Path(args.registry)
    if args.image_dir:
        IMAGE_DIR = Path(args.image_dir)
    if not (args.search or args.ai or args.publish):
        args.search = True
        args.ai = True
    log_path = Path(args.log) if args.log else (IMAGE_DIR / "progress.log")
    log_path.parent.mkdir(parents=True, exist_ok=True)
    log_fp = None
    try:
        log_fp = log_path.open("a", encoding="utf-8")
    except PermissionError:
        print(f"log-locked {log_path}", flush=True)
    real_print = print

    def tee_print(*parts, **kwargs):  # type: ignore[no-untyped-def]
        kwargs["flush"] = True
        real_print(*parts, **kwargs)
        if log_fp is None:
            return
        log_fp.write(" ".join(str(part) for part in parts) + "\n")
        log_fp.flush()

    globals()["print"] = tee_print
    all_books = list_books(args.meta)
    if not args.meta:
        IMAGE_DIR.mkdir(parents=True, exist_ok=True)
        (IMAGE_DIR / "books_meta.json").write_text(
            json.dumps({"books": all_books}, ensure_ascii=False),
            encoding="utf-8",
        )
    books = select_books(all_books, args)
    if args.search and args.limit:
        # --limit counts books not yet attempted, so the next call continues.
        items_now = load_registry()
        untried = [book for book in books if not already_attempted(book["id"], items_now)]
        # select_books already sliced by limit; rebuild from the full filtered set.
        base = select_books(all_books, argparse.Namespace(**{**vars(args), "limit": 0, "offset": args.offset}))
        untried = [book for book in base if not already_attempted(book["id"], items_now)]
        books = untried[: args.limit]
    print("books", len(books), "catalog", len(all_books), flush=True)
    if args.search:
        if not books:
            print("search-done", flush=True)
            if not (args.ai or args.publish):
                if log_fp is not None:
                    log_fp.close()
                return 3
        else:
            print("search", json.dumps(run_search(books), ensure_ascii=False), flush=True)
    if args.ai:
        if args.limit and not args.search:
            items_now = load_registry()
            seen_ids: set[str] = set()
            misses = []
            for book in all_books:
                if book["id"] in seen_ids:
                    continue
                if already_ready(book["id"], items_now):
                    continue
                if str((items_now.get(book["id"]) or {}).get("source") or "") not in {"miss", "error"}:
                    continue
                seen_ids.add(book["id"])
                misses.append(book)
            books = misses[: args.limit]
        print("ai", json.dumps(run_ai(books, force=args.force_ai), ensure_ascii=False), flush=True)
    if args.publish:
        publish("" if args.host == "-" else args.host)
    items = load_registry()
    ready = sum(1 for book in books if already_ready(book["id"], items))
    print(json.dumps({"selected": len(books), "ready": ready, "registry": len(items)}, ensure_ascii=False))
    if log_fp is not None:
        log_fp.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
