"""Fetch authorized reading sources → ECS media/reading/ebooks/{series}/.

Produces the same layout as Harry Potter (series.json + NN/book.txt) so the App
picks them up via GET /api/reading/ebooks/* and cold-start sync.

Run on this PC (sources often unreachable from Guangzhou ECS)::

  python tools/reading/ingest_authorized_sources.py --upload

Does not put media into the APK or git.
"""

from __future__ import annotations

import argparse
import hashlib
import html as html_lib
import json
import re
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_DEFAULT = ROOT / "tmp" / "reading-ebooks-ingest"
REMOTE_EBOOKS = "/opt/acquireenglish/services/api/media/reading/ebooks"
UA = "AcquireEnglish-ReadingIngest/1.0"

# Authors still under PRC life+50 as of 2026-11 (US PD ≠ China PD).
CHINA_BLOCKED_AUTHOR_SLUGS = {"agatha-christie"}


@dataclass
class BookOut:
    index: int
    doc_id: str
    title: str
    title_zh: str
    author: str
    level: str
    plain_text: str
    source_url: str = ""

    @property
    def content_hash(self) -> str:
        return hashlib.sha1(self.plain_text.encode("utf-8")).hexdigest()[:16]

    @property
    def word_count(self) -> int:
        return len(re.findall(r"[A-Za-z0-9']+", self.plain_text))


def _is_ssl_flake(exc: BaseException) -> bool:
    if isinstance(exc, ssl.SSLError):
        return True
    if isinstance(exc, urllib.error.URLError) and exc.reason is not None:
        if isinstance(exc.reason, ssl.SSLError):
            return True
        msg = str(exc.reason).upper()
        return "SSL" in msg or "EOF" in msg
    return False


def _retry_sleep(attempt: int, exc: BaseException) -> None:
    # SSL flakes on some sources need longer gaps between attempts.
    delay = 2.0 * attempt
    if _is_ssl_flake(exc):
        delay = max(delay, 3.5 * attempt)
    time.sleep(min(delay, 18.0))


def _http_get(url: str, *, timeout: int = 45, retries: int = 6) -> str:
    last: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            req = urllib.request.Request(
                url,
                headers={"User-Agent": UA, "Accept": "*/*"},
                method="GET",
            )
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read()
                ctype = (resp.headers.get("Content-Type") or "").lower()
                if "charset=" in ctype:
                    charset = (
                        ctype.split("charset=", 1)[1].split(";")[0].strip() or "utf-8"
                    )
                else:
                    charset = "utf-8"
                try:
                    return raw.decode(charset, errors="replace")
                except LookupError:
                    return raw.decode("utf-8", errors="replace")
        except (urllib.error.URLError, TimeoutError, OSError, ssl.SSLError) as exc:
            last = exc
            if attempt < retries:
                print(
                    f"    retry {attempt}/{retries - 1}: {exc}",
                    flush=True,
                )
            _retry_sleep(attempt, exc)
        except Exception as exc:  # noqa: BLE001
            last = exc
            if attempt < retries:
                _retry_sleep(attempt, exc)
    assert last is not None
    raise last


def _http_get_bytes(url: str, *, timeout: int = 90, retries: int = 6) -> bytes:
    last: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.read()
        except (urllib.error.URLError, TimeoutError, OSError, ssl.SSLError) as exc:
            last = exc
            if attempt < retries:
                print(
                    f"    retry {attempt}/{retries - 1}: {exc}",
                    flush=True,
                )
            _retry_sleep(attempt, exc)
        except Exception as exc:  # noqa: BLE001
            last = exc
            if attempt < retries:
                _retry_sleep(attempt, exc)
    assert last is not None
    raise last


def _strip_tags(chunk: str) -> str:
    chunk = re.sub(r"(?is)<script[^>]*>.*?</script>", " ", chunk)
    chunk = re.sub(r"(?is)<style[^>]*>.*?</style>", " ", chunk)
    chunk = re.sub(r"(?i)<br\s*/?>", "\n", chunk)
    chunk = re.sub(r"(?i)</p>", "\n\n", chunk)
    chunk = re.sub(r"<[^>]+>", " ", chunk)
    chunk = html_lib.unescape(chunk)
    chunk = re.sub(r"[ \t]+", " ", chunk)
    chunk = re.sub(r"\n{3,}", "\n\n", chunk)
    return chunk.strip()


def _paragraphs(html: str, *, min_len: int = 40) -> str:
    parts: list[str] = []
    for m in re.finditer(r"(?is)<p[^>]*>(.*?)</p>", html):
        text = _strip_tags(m.group(1))
        if len(text) < min_len:
            continue
        low = text.lower()
        if any(x in low for x in ("subscribe", "cookie", "votes", "retrieved ")):
            continue
        parts.append(text)
    return "\n\n".join(parts).strip()


def write_series(
    out_root: Path,
    *,
    series_id: str,
    series_title: str,
    author: str,
    books: list[BookOut],
    note: str,
) -> Path:
    series_dir = out_root / series_id
    series_dir.mkdir(parents=True, exist_ok=True)
    items = []
    for book in books:
        book_dir = series_dir / f"{book.index:02d}"
        book_dir.mkdir(parents=True, exist_ok=True)
        (book_dir / "book.txt").write_text(book.plain_text, encoding="utf-8")
        meta = {
            "doc_id": book.doc_id,
            "index": book.index,
            "title": book.title,
            "title_zh": book.title_zh,
            "display_title": book.title
            if not book.title_zh
            else f"{book.title}（{book.title_zh}）",
            "author": book.author,
            "series_id": series_id,
            "series_title": series_title,
            "word_count": book.word_count,
            "content_hash": book.content_hash,
            "level": book.level,
            "source_url": book.source_url,
            "format": "plain_text",
        }
        (book_dir / "meta.json").write_text(
            json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        items.append(
            {
                **meta,
                "rel_text": f"{book.index:02d}/book.txt",
                "rel_meta": f"{book.index:02d}/meta.json",
            }
        )
    manifest = {
        "series_id": series_id,
        "series_title": series_title,
        "author": author,
        "count": len(items),
        "books": items,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "note": note,
    }
    (series_dir / "series.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"[ok] {series_id}: {len(items)} books → {series_dir}", flush=True)
    return series_dir


def ingest_lit2go(out_root: Path, *, limit: int) -> Path | None:
    print("[lit2go] listing books…", flush=True)
    page = _http_get("https://etc.usf.edu/lit2go/books/")
    refs = []
    for m in re.finditer(
        r'href="(https://etc\.usf\.edu/lit2go/(\d+)/([^"/]+)/)"[^>]*>([^<]{2,120})</a>',
        page,
        flags=re.I,
    ):
        url, bid, _slug, title = m.group(1), m.group(2), m.group(3), html_lib.unescape(
            re.sub(r"\s+", " ", m.group(4)).strip()
        )
        if "index" in title.lower():
            continue
        refs.append((bid, title, url))
    # unique by id, sort by title
    by_id = {bid: (title, url) for bid, title, url in refs}
    ordered = sorted(by_id.items(), key=lambda x: x[1][0].lower())[:limit]
    books: list[BookOut] = []
    for i, (bid, (title, url)) in enumerate(ordered, start=1):
        print(f"  [{i}/{len(ordered)}] {title}", flush=True)
        try:
            book_html = _http_get(url)
            chapters = list(
                dict.fromkeys(
                    re.findall(
                        r'href="(https://etc\.usf\.edu/lit2go/\d+/[^"]+/\d+/[^"]+/)"',
                        book_html,
                        flags=re.I,
                    )
                )
            )
            chunks: list[str] = []
            if not chapters:
                text = _paragraphs(book_html, min_len=20)
                if text:
                    chunks.append(text)
            for ch_url in chapters[:40]:
                ch_html = _http_get(ch_url)
                passage = re.search(
                    r'(?is)class="[^"]*passage[^"]*"[^>]*>(.*?)</div>', ch_html
                )
                slice_html = passage.group(1) if passage else ch_html
                text = _paragraphs(slice_html, min_len=20)
                if text:
                    chunks.append(text)
                time.sleep(0.15)
            plain = "\n\n".join(chunks).strip()
            if len(plain) < 400:
                print(f"    skip short ({len(plain)})", flush=True)
                continue
            books.append(
                BookOut(
                    index=len(books) + 1,
                    doc_id=f"ebook-lit2go-{len(books) + 1:02d}",
                    title=title,
                    title_zh="",
                    author="Lit2Go / USF",
                    level="B1",
                    plain_text=plain,
                    source_url=url,
                )
            )
        except Exception as exc:  # noqa: BLE001
            print(f"    fail: {exc}", flush=True)
    if not books:
        return None
    return write_series(
        out_root,
        series_id="lit2go",
        series_title="Lit2Go 公版听读",
        author="University of South Florida · Lit2Go",
        books=books,
        note="Authorized Lit2Go plain text. Not bundled into the APK.",
    )


def ingest_newsinlevels(out_root: Path, *, limit: int) -> Path | None:
    print("[newsinlevels] RSS…", flush=True)
    xml = _http_get("https://www.newsinlevels.com/feed/")
    items = []
    for m in re.finditer(r"<item>(.*?)</item>", xml, flags=re.S):
        body = m.group(1)
        title_m = re.search(r"<title[^>]*>(.*?)</title>", body, flags=re.S)
        link_m = re.search(r"<link[^>]*>(.*?)</link>", body, flags=re.S)
        if not title_m or not link_m:
            continue
        title = html_lib.unescape(
            re.sub(r"<!\[CDATA\[|\]\]>", "", title_m.group(1)).strip()
        )
        link = re.sub(r"<!\[CDATA\[|\]\]>", "", link_m.group(1)).strip().split("?")[0]
        low = title.lower()
        level = "A2"
        if "level 1" in low:
            level = "A1"
        elif "level 2" in low:
            level = "A2"
        elif "level 3" in low:
            level = "B1"
        title_clean = re.sub(
            r"\s*[–-]\s*level\s*\d+\s*$", "", title, flags=re.I
        ).strip()
        items.append((title_clean, link, level))
    books: list[BookOut] = []
    for title, link, level in items[:limit]:
        print(f"  {title} ({level})", flush=True)
        try:
            page = _http_get(link)
            plain = _paragraphs(page, min_len=40)
            if len(plain) < 120:
                continue
            books.append(
                BookOut(
                    index=len(books) + 1,
                    doc_id=f"ebook-newsinlevels-{len(books) + 1:02d}",
                    title=title,
                    title_zh="",
                    author="News in Levels",
                    level=level,
                    plain_text=plain,
                    source_url=link,
                )
            )
            time.sleep(0.2)
        except Exception as exc:  # noqa: BLE001
            print(f"    fail: {exc}", flush=True)
    if not books:
        return None
    return write_series(
        out_root,
        series_id="newsinlevels",
        series_title="News in Levels 分级新闻",
        author="News in Levels",
        books=books,
        note="Authorized News in Levels articles. Not bundled into the APK.",
    )


def ingest_freekids(out_root: Path, *, limit: int) -> Path | None:
    print("[freekids] WP JSON…", flush=True)
    url = (
        "https://freekidsbooks.org/wp-json/wp/v2/posts"
        f"?per_page={min(limit, 20)}&_fields=id,link,title,excerpt,content"
    )
    raw = _http_get(url)
    data = json.loads(raw)
    books: list[BookOut] = []
    for item in data:
        if not isinstance(item, dict):
            continue
        title_obj = item.get("title") or {}
        title = html_lib.unescape(
            (title_obj.get("rendered") if isinstance(title_obj, dict) else str(title_obj))
            or ""
        ).strip()
        link = str(item.get("link") or "").strip()
        content = item.get("content") or {}
        html_body = (
            content.get("rendered") if isinstance(content, dict) else ""
        ) or ""
        plain = _paragraphs(html_body, min_len=40)
        if len(plain) < 120 or not title or not link:
            continue
        books.append(
            BookOut(
                index=len(books) + 1,
                doc_id=f"ebook-freekids-{len(books) + 1:02d}",
                title=title,
                title_zh="",
                author="Free Kids Books",
                level="A1",
                plain_text=plain,
                source_url=link,
            )
        )
    if not books:
        return None
    return write_series(
        out_root,
        series_id="freekids",
        series_title="Free Kids Books",
        author="Free Kids Books",
        books=books,
        note="Authorized Free Kids Books text. Not bundled into the APK.",
    )


def ingest_onestop(out_root: Path, *, limit: int) -> Path | None:
    print("[onestop] GitHub contents…", flush=True)
    api = (
        "https://api.github.com/repos/nishkalavallabhi/"
        "OneStopEnglishCorpus/contents/Texts-SeparatedByReadingLevel"
    )
    listing = json.loads(_http_get(api))
    files = []
    for level_dir in listing:
        if not isinstance(level_dir, dict) or level_dir.get("type") != "dir":
            continue
        name = level_dir.get("name") or ""
        level = "Int"
        if "Ele" in name:
            level = "A2"
        elif "Adv" in name:
            level = "B2"
        elif "Int" in name:
            level = "B1"
        children = json.loads(_http_get(level_dir["url"]))
        for child in children:
            if not isinstance(child, dict):
                continue
            if not str(child.get("name") or "").endswith(".txt"):
                continue
            download = child.get("download_url")
            if not download:
                continue
            files.append((level, child["name"], download))
        if len(files) >= limit * 2:
            break
    books: list[BookOut] = []
    for level, name, download in files[:limit]:
        print(f"  {name} ({level})", flush=True)
        try:
            text = _http_get(download).strip()
            if len(text) < 80:
                continue
            title = re.sub(r"\.txt$", "", name, flags=re.I).replace("_", " ")
            books.append(
                BookOut(
                    index=len(books) + 1,
                    doc_id=f"ebook-onestop-{len(books) + 1:02d}",
                    title=title,
                    title_zh="",
                    author="OneStopEnglishCorpus",
                    level=level,
                    plain_text=text,
                    source_url=download,
                )
            )
            time.sleep(0.1)
        except Exception as exc:  # noqa: BLE001
            print(f"    fail: {exc}", flush=True)
    if not books:
        return None
    return write_series(
        out_root,
        series_id="onestop",
        series_title="OneStopEnglish 分级新闻",
        author="OneStopEnglishCorpus · CC BY-SA 4.0",
        books=books,
        note="CC BY-SA 4.0 graded news static corpus. Adaptations must share alike.",
    )


def ingest_se_classics(out_root: Path, *, limit: int) -> Path | None:
    """Featured Standard Ebooks via GitHub source zip (China-PD filtered)."""
    featured = [
        ("l-frank-baum", "the-wonderful-wizard-of-oz", "The Wonderful Wizard of Oz", "绿野仙踪", "L. Frank Baum"),
        ("jane-austen", "pride-and-prejudice", "Pride and Prejudice", "傲慢与偏见", "Jane Austen"),
        ("lewis-carroll", "alices-adventures-in-wonderland", "Alice’s Adventures in Wonderland", "爱丽丝漫游奇境", "Lewis Carroll"),
        ("arthur-conan-doyle", "the-adventures-of-sherlock-holmes", "The Adventures of Sherlock Holmes", "福尔摩斯探案集", "Arthur Conan Doyle"),
        ("robert-louis-stevenson", "treasure-island", "Treasure Island", "金银岛", "Robert Louis Stevenson"),
        ("mark-twain", "the-adventures-of-huckleberry-finn", "Adventures of Huckleberry Finn", "哈克贝利·费恩历险记", "Mark Twain"),
        ("mary-shelley", "frankenstein", "Frankenstein", "弗兰肯斯坦", "Mary Shelley"),
        ("bram-stoker", "dracula", "Dracula", "德古拉", "Bram Stoker"),
    ]
    books: list[BookOut] = []
    print("[standardebooks] GitHub zips…", flush=True)
    for author_slug, work, title, title_zh, author in featured[:limit]:
        if author_slug in CHINA_BLOCKED_AUTHOR_SLUGS:
            continue
        slug = f"{author_slug}_{work}"
        url = f"https://github.com/standardebooks/{slug}/archive/refs/heads/master.zip"
        print(f"  {title}", flush=True)
        try:
            data = _http_get_bytes(url, timeout=120)
            text = _extract_text_from_se_zip(data)
            if len(text) < 500:
                print(f"    skip short ({len(text)})", flush=True)
                continue
            books.append(
                BookOut(
                    index=len(books) + 1,
                    doc_id=f"ebook-se-classics-{len(books) + 1:02d}",
                    title=title,
                    title_zh=title_zh,
                    author=author,
                    level="B1",
                    plain_text=text,
                    source_url=f"https://standardebooks.org/ebooks/{author_slug}/{work}",
                )
            )
        except Exception as exc:  # noqa: BLE001
            print(f"    fail: {exc}", flush=True)
    if not books:
        return None
    return write_series(
        out_root,
        series_id="se-classics",
        series_title="Standard Ebooks 名著精选",
        author="Standard Ebooks · 公版文本 / 排版 CC0",
        books=books,
        note="US public-domain texts with China copyright filter. Not in APK.",
    )


def _extract_text_from_se_zip(data: bytes) -> str:
    import io
    import zipfile

    parts: list[str] = []
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        names = [
            n
            for n in zf.namelist()
            if n.lower().endswith((".xhtml", ".html", ".htm"))
            and "/text/" in n.replace("\\", "/").lower()
        ]
        if not names:
            names = [
                n
                for n in zf.namelist()
                if n.lower().endswith((".xhtml", ".html", ".htm"))
            ]
        skip = ("toc", "nav", "colophon", "titlepage", "cover", "copyright", "imprint")
        for name in sorted(names):
            base = name.replace("\\", "/").split("/")[-1].lower()
            if any(s in base for s in skip):
                continue
            raw = zf.read(name).decode("utf-8", errors="replace")
            text = _paragraphs(raw, min_len=20)
            if text:
                parts.append(text)
    return "\n\n".join(parts).strip()


def upload_series(local: Path, ssh_host: str) -> None:
    remote_parent = REMOTE_EBOOKS
    subprocess.run(["ssh", ssh_host, f"mkdir -p {remote_parent}"], check=True)
    # Replace remote series dir
    subprocess.run(
        ["ssh", ssh_host, f"rm -rf {remote_parent}/{local.name}"],
        check=True,
    )
    subprocess.run(
        ["scp", "-r", str(local), f"{ssh_host}:{remote_parent}/"],
        check=True,
    )
    print(f"[upload] {local.name} → {ssh_host}:{remote_parent}/", flush=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=OUT_DEFAULT)
    ap.add_argument("--upload", action="store_true")
    ap.add_argument("--ssh-host", default="acquireenglish")
    ap.add_argument("--lit2go", type=int, default=12)
    ap.add_argument("--nil", type=int, default=24)
    ap.add_argument("--freekids", type=int, default=12)
    ap.add_argument("--onestop", type=int, default=30)
    ap.add_argument("--se", type=int, default=8)
    ap.add_argument(
        "--only",
        choices=("lit2go", "nil", "freekids", "onestop", "se", "all"),
        default="all",
    )
    ap.add_argument(
        "--reuse-local",
        action="store_true",
        help="Also upload any existing series.json folders under --out",
    )
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    built: list[Path] = []

    def _run(name: str, fn) -> None:
        try:
            p = fn()
            if p:
                built.append(p)
                if args.upload:
                    try:
                        upload_series(p, args.ssh_host)
                    except Exception as exc:  # noqa: BLE001
                        print(f"[upload fail] {name}: {exc}", flush=True)
        except Exception as exc:  # noqa: BLE001
            print(f"[{name}] skipped after error: {exc}", flush=True)

    if args.only in ("all", "lit2go") and args.lit2go > 0:
        existing = args.out / "lit2go" / "series.json"
        if existing.is_file() and args.reuse_local:
            built.append(args.out / "lit2go")
            if args.upload:
                try:
                    upload_series(args.out / "lit2go", args.ssh_host)
                except Exception as exc:  # noqa: BLE001
                    print(f"[upload fail] lit2go: {exc}", flush=True)
        else:
            _run("lit2go", lambda: ingest_lit2go(args.out, limit=args.lit2go))
    if args.only in ("all", "nil") and args.nil > 0:
        _run("nil", lambda: ingest_newsinlevels(args.out, limit=args.nil))
    if args.only in ("all", "freekids") and args.freekids > 0:
        _run("freekids", lambda: ingest_freekids(args.out, limit=args.freekids))
    if args.only in ("all", "onestop") and args.onestop > 0:
        _run("onestop", lambda: ingest_onestop(args.out, limit=args.onestop))
    if args.only in ("all", "se") and args.se > 0:
        _run("se", lambda: ingest_se_classics(args.out, limit=args.se))

    if args.reuse_local:
        for series_json in args.out.glob("*/series.json"):
            series_dir = series_json.parent
            if series_dir not in built:
                built.append(series_dir)
                if args.upload:
                    try:
                        upload_series(series_dir, args.ssh_host)
                    except Exception as exc:  # noqa: BLE001
                        print(f"[upload fail] {series_dir.name}: {exc}", flush=True)

    if not built:
        print("nothing built", file=sys.stderr)
        return 1

    if args.upload:
        subprocess.run(
            [
                "ssh",
                args.ssh_host,
                f"ls {REMOTE_EBOOKS} && "
                f"python3 -c \"import json,pathlib; r=pathlib.Path('{REMOTE_EBOOKS}'); "
                f"print([(p.name, json.loads((p/'series.json').read_text()).get('count')) "
                f"for p in sorted(r.iterdir()) if (p/'series.json').is_file()])\"",
            ],
            check=False,
        )
    print(f"done: {len(built)} series", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
