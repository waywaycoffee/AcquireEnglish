"""Fetch pictorial classic covers on this PC (Open Library) and upload to ECS.

The first Open Library hit is often a blank cloth binding. This script keeps
the same cache layout as 绿野仙踪 (`media/reading/covers/{key}.jpg`) but
prefers a work-level jacket with real artwork.

Guangzhou ECS often cannot reach openlibrary.org; seed from this PC:

  python tools/reading/seed_book_covers.py
  python tools/reading/seed_book_covers.py --upload

Cover keys use the ``p:`` title prefix so a pictorial re-seed does not reuse
a previously cached cloth file.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import re
import ssl
import subprocess
import time
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image, ImageStat

_SSL = ssl.create_default_context()
_SSL.check_hostname = False
_SSL.verify_mode = ssl.CERT_NONE

USER_AGENT = "AcquireEnglish-ReadingCovers/1.0"
TITLE_PAREN = re.compile(r"[\(（][^\)）]*[\)）]")
PUBLIC_BASE = "https://acquireenglish.curlhairai.com"
REJECT_TITLE = re.compile(
    r"sparknotes|cliffsnotes|study guide|workbook|summary|coloring|"
    r"criticism|companion|cookbook|annotated notes",
    re.I,
)

FEATURED = [
    {"doc_id": "se:l-frank-baum/the-wonderful-wizard-of-oz", "title": "The Wonderful Wizard of Oz", "author": "L. Frank Baum"},
    {"doc_id": "se:jane-austen/pride-and-prejudice", "title": "Pride and Prejudice", "author": "Jane Austen"},
    {"doc_id": "se:mary-shelley/frankenstein", "title": "Frankenstein", "author": "Mary Shelley"},
    {"doc_id": "se:bram-stoker/dracula", "title": "Dracula", "author": "Bram Stoker"},
    {"doc_id": "se:lewis-carroll/alices-adventures-in-wonderland", "title": "Alice's Adventures in Wonderland", "author": "Lewis Carroll"},
    {"doc_id": "se:arthur-conan-doyle/the-adventures-of-sherlock-holmes", "title": "The Adventures of Sherlock Holmes", "author": "Arthur Conan Doyle"},
    {"doc_id": "se:charles-dickens/a-christmas-carol", "title": "A Christmas Carol", "author": "Charles Dickens"},
    {"doc_id": "se:robert-louis-stevenson/treasure-island", "title": "Treasure Island", "author": "Robert Louis Stevenson"},
    {"doc_id": "se:jonathan-swift/gullivers-travels", "title": "Gulliver's Travels", "author": "Jonathan Swift"},
    {"doc_id": "se:mark-twain/the-adventures-of-huckleberry-finn", "title": "Adventures of Huckleberry Finn", "author": "Mark Twain"},
    {"doc_id": "se:herman-melville/moby-dick", "title": "Moby Dick", "author": "Herman Melville"},
    {"doc_id": "se:jules-verne/twenty-thousand-leagues-under-the-seas", "title": "Twenty Thousand Leagues Under the Seas", "author": "Jules Verne"},
    {"doc_id": "se:jack-london/the-call-of-the-wild", "title": "The Call of the Wild", "author": "Jack London"},
    {"doc_id": "se:louisa-may-alcott/little-women", "title": "Little Women", "author": "Louisa May Alcott"},
    {"doc_id": "se:charlotte-bronte/jane-eyre", "title": "Jane Eyre", "author": "Charlotte Brontë"},
    {"doc_id": "se:oscar-wilde/the-picture-of-dorian-gray", "title": "The Picture of Dorian Gray", "author": "Oscar Wilde"},
    {"doc_id": "se:h-g-wells/the-war-of-the-worlds", "title": "The War of the Worlds", "author": "H. G. Wells"},
]

PINNED_COVER_IDS = {
    "se:l-frank-baum/the-wonderful-wizard-of-oz": 552443,
    "se:jane-austen/pride-and-prejudice": 12645114,
    "se:mary-shelley/frankenstein": 15266215,
    "se:jules-verne/twenty-thousand-leagues-under-the-seas": 1893213,
}


def normalize_title(title: str) -> str:
    text = (title or "").strip()
    text = TITLE_PAREN.sub("", text)
    text = (
        text.replace("\u2019", "'")
        .replace("\u2018", "'")
        .replace("\u02bc", "'")
        .replace("\u00eb", "e")
        .replace("\u00e9", "e")
    )
    text = re.sub(r"\s+", " ", text).strip(" -–—")
    return text


def cover_key(title: str) -> str:
    raw = f"p:{normalize_title(title).lower()}"
    return hashlib.sha1(raw.encode("utf-8")).hexdigest()[:20]


def http_json(url: str, timeout: float = 25) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout, context=_SSL) as resp:
        return json.loads(resp.read().decode("utf-8"))


def http_bytes(url: str, timeout: float = 25) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/*"})
    with urllib.request.urlopen(req, timeout=timeout, context=_SSL) as resp:
        return resp.read()


def _author_hit(names: object, author: str) -> bool:
    last = normalize_title(author).lower().split()[-1] if author else ""
    if not last or not isinstance(names, list):
        return False
    return any(last in str(name).lower() for name in names)


def _title_hit(hit: str, wanted: str) -> bool:
    left = normalize_title(hit).lower()
    right = normalize_title(wanted).lower()
    if not left or not right or REJECT_TITLE.search(left):
        return False
    return left == right or left.startswith(right + " ") or right.startswith(left + " ")


def find_works(title: str, author: str) -> list[str]:
    q = normalize_title(title)
    params = urllib.parse.urlencode({"title": q, "author": author, "fields": "key,title,author_name,edition_count", "limit": 8})
    data = http_json(f"https://openlibrary.org/search.json?{params}")
    ranked: list[tuple[int, str]] = []
    for doc in data.get("docs") or []:
        if not isinstance(doc, dict) or not _title_hit(str(doc.get("title") or ""), q):
            continue
        if author and not _author_hit(doc.get("author_name"), author):
            continue
        key = str(doc.get("key") or "")
        if key.startswith("/works/"):
            ranked.append((int(doc.get("edition_count") or 0), key))
    ranked.sort(reverse=True)
    return [key for _, key in ranked]


def work_cover_ids(work_key: str) -> list[int]:
    data = http_json(f"https://openlibrary.org{work_key}.json")
    ids: list[int] = []
    for cover in data.get("covers") or []:
        if isinstance(cover, int) and cover > 0 and cover not in ids:
            ids.append(cover)
    return ids


def edition_cover_ids(work_key: str, title: str, limit: int = 20) -> list[int]:
    data = http_json(f"https://openlibrary.org{work_key}/editions.json?limit={limit}")
    ids: list[int] = []
    for entry in data.get("entries") or []:
        if not isinstance(entry, dict) or not _title_hit(str(entry.get("title") or ""), title):
            continue
        for cover in entry.get("covers") or []:
            if isinstance(cover, int) and cover > 0 and cover not in ids:
                ids.append(cover)
            if len(ids) >= 8:
                return ids
    return ids


def pictorial_score(data: bytes) -> tuple[float, dict]:
    try:
        image = Image.open(io.BytesIO(data)).convert("RGB")
    except Exception as exc:  # noqa: BLE001
        return -1.0, {"reason": f"decode:{exc}"[:80]}
    width, height = image.size
    if width < 220 or height < 300:
        return -1.0, {"reason": "small"}
    aspect = width / height
    if aspect < 0.45 or aspect > 0.92:
        return -1.0, {"reason": "aspect"}

    def region_std(box: tuple[int, int, int, int]) -> float:
        stat = ImageStat.Stat(image.crop(box))
        return sum(stat.stddev) / 3

    left = region_std((0, 0, width // 3, height))
    mid = region_std((width // 3, 0, 2 * width // 3, height))
    right = region_std((2 * width // 3, 0, width, height))
    detail = min(left, mid, right)
    flat_side = min(left, right)
    mean_std = (left + mid + right) / 3
    if mean_std < 28 or flat_side < 18 or detail < 16:
        return -1.0, {"reason": "flat"}
    score = detail * 1.5 + mean_std + min(len(data) / 2500, 36)
    if flat_side < 26:
        score -= 12
    return score, {"score": round(score, 1), "bytes": len(data)}


def download_cover(cover_id: int) -> bytes | None:
    try:
        data = http_bytes(f"https://covers.openlibrary.org/b/id/{cover_id}-L.jpg?default=false")
    except Exception:  # noqa: BLE001
        return None
    if len(data) < 8000:
        return None
    return data


def choose_cover(book: dict) -> tuple[int, bytes, dict] | None:
    pinned = PINNED_COVER_IDS.get(book["doc_id"])
    if pinned:
        data = download_cover(pinned)
        if data:
            score, meta = pictorial_score(data)
            return pinned, data, {**meta, "score": round(score, 1), "pinned": True}
    works = find_works(book["title"], book["author"])
    candidates: list[int] = []
    for work_key in works[:1]:
        for cover_id in work_cover_ids(work_key)[:8]:
            if cover_id not in candidates:
                candidates.append(cover_id)
    if len(candidates) < 3 and works:
        for cover_id in edition_cover_ids(works[0], book["title"]):
            if cover_id not in candidates:
                candidates.append(cover_id)
            if len(candidates) >= 8:
                break
    best: tuple[float, int, bytes, dict] | None = None
    for cover_id in candidates:
        data = download_cover(cover_id)
        time.sleep(0.05)
        if not data:
            continue
        score, meta = pictorial_score(data)
        if score < 0:
            continue
        if best is None or score > best[0]:
            best = (score, cover_id, data, meta)
    if best is None:
        return None
    score, cover_id, data, meta = best
    return cover_id, data, {**meta, "score": round(score, 1)}


def seed(out_dir: Path) -> dict:
    covers_dir = out_dir / "reading" / "covers"
    covers_dir.mkdir(parents=True, exist_ok=True)
    index: dict = {}
    results = []
    for book in FEATURED:
        title = book["title"]
        key = cover_key(title)
        rel = f"covers/{key}.jpg"
        try:
            chosen = choose_cover(book)
            if chosen is None:
                results.append({"title": title, "message": "not_found"})
                print("miss", title, flush=True)
                continue
            cover_id, data, meta = chosen
            (covers_dir / f"{key}.jpg").write_bytes(data)
            index[key] = {
                "relative": rel,
                "title": normalize_title(title),
                "author": book["author"],
                "source": "openlibrary",
                "cover_id": cover_id,
                "updated": time.time(),
                "doc_id": book["doc_id"],
            }
            results.append({"title": title, "message": "ok", "key": key, "cover_id": cover_id})
            print("ok", title, cover_id, key, flush=True)
        except Exception as exc:  # noqa: BLE001
            results.append({"title": title, "message": "error", "error": str(exc)[:200]})
            print("fail", title, exc, flush=True)
    (covers_dir / "index.json").write_text(json.dumps(index, ensure_ascii=False, indent=2), encoding="utf-8")
    found = sum(1 for row in results if row.get("message") == "ok")
    return {"count": len(results), "found": found, "covers": results}


def upload(out_dir: Path, host: str) -> None:
    covers_dir = out_dir / "reading" / "covers"
    remote = "/opt/acquireenglish/services/api/media/reading/covers"
    subprocess.run(["ssh", host, f"mkdir -p {remote}"], check=True)
    for path in sorted(covers_dir.iterdir()):
        if path.suffix.lower() not in {".jpg", ".jpeg", ".png", ".json"}:
            continue
        subprocess.run(["scp", str(path), f"{host}:{remote}/{path.name}"], check=True)
        print("uploaded", path.name)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upload", action="store_true")
    parser.add_argument("--host", default="acquireenglish")
    parser.add_argument("--out", default=str(Path(".tmp_covers_media")))
    args = parser.parse_args()
    result = seed(Path(args.out))
    print(json.dumps({"count": result["count"], "found": result["found"]}, indent=2))
    if args.upload:
        upload(Path(args.out), args.host)
    return 0 if result["found"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
