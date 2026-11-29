"""Seed chapter illustrations for PD classics onto ECS (never in the APK).

Licensed sources only:
  1. Project Gutenberg illustrated HTML (when reachable from this PC)
  2. Curated Wikimedia Commons file titles in illustrations_catalog.json
  3. Optional per-book overrides: illustrations_manual.json next to this script

Upload (same pattern as seed_book_covers.py):

  python tools/reading/seed_chapter_illustrations.py --upload
  python tools/reading/seed_chapter_illustrations.py --doc-id se:l-frank-baum/the-wonderful-wizard-of-oz
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import ssl
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

_SSL = ssl.create_default_context()
_SSL.check_hostname = False
_SSL.verify_mode = ssl.CERT_NONE

USER_AGENT = "AcquireEnglish-ReadingIllustrations/1.0 (educational)"
PUBLIC_BASE = "https://acquireenglish.curlhairai.com"
ROOT = Path(__file__).resolve().parent
CATALOG_PATH = ROOT / "illustrations_catalog.json"
MANUAL_PATH = ROOT / "illustrations_manual.json"

_CHAPTER_RE = re.compile(
    r"(?im)^(?:chapter|chapitre)\s+([IVXLCDM]+|\d+)\b[^\n]{0,120}"
)
_IMG_RE = re.compile(r'(?is)<img\b[^>]+src=["\']([^"\']+)["\'][^>]*(?:alt=["\']([^"\']*)["\'])?')
_H2_RE = re.compile(r"(?is)<h2[^>]*>(.*?)</h2>")


def doc_slug(doc_id: str) -> str:
    raw = (doc_id or "").strip().lower()
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]
    safe = re.sub(r"[^a-z0-9]+", "-", raw.replace(":", "_")).strip("-")[:48]
    return f"{safe}-{digest}" if safe else digest


def catalog_stable_doc_id(source_id: str) -> str:
    """Same as ReadingCatalogEntry.stableDocId / API catalog_stable_doc_id."""
    digest = hashlib.sha1((source_id or "").encode("utf-8")).hexdigest()[:16]
    return f"catalog_{digest}"


def index_alias_ids(doc_id: str) -> list[str]:
    """Shelf ids that should point at this package in index.json."""
    sid = (doc_id or "").strip()
    if not sid:
        return []
    out = [sid, catalog_stable_doc_id(sid)]
    if sid.startswith("se:"):
        path = sid[3:]
        if path:
            out.append(catalog_stable_doc_id(f"se-new:{path}"))
    return out


def http_bytes(url: str, timeout: float = 90) -> bytes:
    req = urllib.request.Request(
        url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"}
    )
    with urllib.request.urlopen(req, timeout=timeout, context=_SSL) as resp:
        return resp.read()


def http_text(url: str, timeout: float = 90) -> str:
    return http_bytes(url, timeout=timeout).decode("utf-8", "replace")


def resolve_url(base: str, href: str) -> str:
    href = (href or "").strip()
    if not href or href.startswith("data:"):
        return ""
    return urllib.parse.urljoin(base, href)


def _wikimedia_api(params: dict) -> dict:
    url = "https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode(params)
    for attempt in range(5):
        try:
            return json.loads(http_text(url, timeout=60))
        except urllib.error.HTTPError as exc:
            if exc.code in (429, 503) and attempt < 4:
                time.sleep(2.0 * (attempt + 1))
                continue
            raise
    return {}


def wikimedia_thumb_urls(file_titles: list[str], width: int = 1200) -> dict[str, str]:
    """Resolve Commons file titles to hotlinkable thumb URLs (batched)."""
    out: dict[str, str] = {}
    titles = [
        t if t.startswith("File:") else f"File:{t}"
        for t in file_titles
        if isinstance(t, str) and t.strip()
    ]
    for i in range(0, len(titles), 20):
        batch = titles[i : i + 20]
        data = _wikimedia_api(
            {
                "action": "query",
                "format": "json",
                "titles": "|".join(batch),
                "prop": "imageinfo",
                "iiprop": "url",
                "iiurlwidth": str(width),
            }
        )
        pages = data.get("query", {}).get("pages") or {}
        for page in pages.values():
            if int(page.get("ns", 0)) < 0:
                continue
            title = str(page.get("title") or "")
            ii = (page.get("imageinfo") or [{}])[0]
            url = str(ii.get("thumburl") or ii.get("url") or "")
            if title and url:
                out[title] = url
        time.sleep(1.5)
    return out


def ext_from_url(url: str) -> str:
    path = urllib.parse.urlparse(url).path.lower()
    for ext in (".jpg", ".jpeg", ".png", ".webp", ".gif"):
        if path.endswith(ext):
            return ext if ext != ".jpeg" else ".jpg"
    return ".jpg"


def try_gutenberg_chapters(book: dict) -> list[dict] | None:
    html_url = str(book.get("gutenberg_html") or "").strip()
    base = str(book.get("gutenberg_base") or "").strip()
    if not html_url:
        return None
    try:
        html = http_text(html_url)
    except Exception as exc:  # noqa: BLE001
        print("gutenberg skip", book.get("doc_id"), exc)
        return None
    if not base:
        base = html_url.rsplit("/", 1)[0] + "/"

    parts = re.split(r"(?is)(<h2\b[^>]*>.*?</h2>)", html)
    chapters: list[dict] = []
    current_title = ""
    buf = ""
    idx = 0

    def flush_section(title: str, section_html: str) -> None:
        nonlocal idx
        if not section_html.strip():
            return
        m = _CHAPTER_RE.search(re.sub(r"<[^>]+>", " ", title + "\n" + section_html))
        if not m and not _CHAPTER_RE.search(re.sub(r"<[^>]+>", " ", title)):
            return
        imgs = _IMG_RE.findall(section_html)
        if not imgs:
            return
        src, alt = imgs[0]
        img_url = resolve_url(base, src)
        if not img_url:
            return
        idx += 1
        plain_title = re.sub(r"<[^>]+>", " ", title).strip()
        plain_title = re.sub(r"\s+", " ", plain_title)
        chapters.append(
            {
                "chapter_index": idx,
                "chapter_title": plain_title or f"Chapter {idx}",
                "source_url": img_url,
                "caption": (alt or plain_title or "").strip()[:240],
                "license_note": "Project Gutenberg illustrated edition (public domain)",
            }
        )

    for part in parts:
        if _H2_RE.match(part):
            if buf:
                flush_section(current_title, buf)
                buf = ""
            current_title = re.sub(r"<[^>]+>", " ", part).strip()
        else:
            buf += part
    if buf:
        flush_section(current_title, buf)
    return chapters or None


def wikimedia_chapters(book: dict) -> list[dict]:
    titles = book.get("wikimedia_chapters") or []
    clean = [str(t).strip() for t in titles if isinstance(t, str) and t.strip()]
    urls = wikimedia_thumb_urls(clean)
    out: list[dict] = []
    for i, title in enumerate(clean, start=1):
        norm = title if title.startswith("File:") else f"File:{title}"
        url = urls.get(norm, "")
        if not url:
            print("wikimedia miss", title)
            continue
        caption = norm.replace("File:", "").rsplit(".", 1)[0]
        out.append(
            {
                "chapter_index": i,
                "chapter_title": f"Chapter {i}",
                "source_url": url,
                "caption": caption[:240],
                "license_note": book.get("license") or "Wikimedia Commons",
                "wikimedia_file": norm,
            }
        )
    return out


def download_chapter_images(
    slug: str, chapters: list[dict], ill_dir: Path
) -> list[dict]:
    manifest_chapters: list[dict] = []
    for ch in chapters:
        idx = int(ch["chapter_index"])
        src = str(ch.get("source_url") or "")
        if not src:
            continue
        data = b""
        for attempt in range(4):
            try:
                data = http_bytes(src)
                break
            except urllib.error.HTTPError as exc:
                if exc.code in (429, 503) and attempt < 3:
                    time.sleep(2.5 * (attempt + 1))
                    continue
                print("download fail", idx, exc)
                data = b""
                break
            except Exception as exc:  # noqa: BLE001
                print("download fail", idx, exc)
                data = b""
                break
        if not data:
            continue
        if len(data) < 512:
            print("download tiny", idx, len(data))
            continue
        ext = ext_from_url(src)
        dest = ill_dir / f"ch{idx:02d}{ext}"
        rel = f"illustrations/{slug}/ch{idx:02d}{ext}"
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        manifest_chapters.append(
            {
                "chapter_index": idx,
                "chapter_title": ch.get("chapter_title") or f"Chapter {idx}",
                "relative": rel,
                "caption": ch.get("caption") or "",
                "attribution": ch.get("license_note") or ch.get("wikimedia_file") or "",
                "source_url": src,
            }
        )
        print("ok", slug, idx, len(data), rel)
        time.sleep(0.2)
    return manifest_chapters


def seed_book(book: dict, out_dir: Path) -> dict:
    doc_id = str(book["doc_id"])
    slug = doc_slug(doc_id)
    ill_dir = out_dir / "reading" / "illustrations" / slug
    ill_dir.mkdir(parents=True, exist_ok=True)

    chapters = try_gutenberg_chapters(book)
    source = "project_gutenberg"
    if not chapters:
        chapters = wikimedia_chapters(book)
        source = str(book.get("source") or "wikimedia_commons")

    if not chapters:
        return {"doc_id": doc_id, "message": "no_chapters", "slug": slug}

    manifest_chapters = download_chapter_images(slug, chapters, ill_dir)
    manifest = {
        "doc_id": doc_id,
        "slug": slug,
        "title": book.get("title") or "",
        "title_zh": book.get("title_zh") or "",
        "source": source,
        "license": book.get("license") or "Public domain",
        "updated": time.time(),
        "chapters": manifest_chapters,
    }
    (ill_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    return {
        "doc_id": doc_id,
        "slug": slug,
        "message": "ok" if manifest_chapters else "empty",
        "chapters": len(manifest_chapters),
        "manifest_url": f"{PUBLIC_BASE}/media/reading/illustrations/{slug}/manifest.json",
    }


def load_catalog() -> list[dict]:
    books = json.loads(CATALOG_PATH.read_text(encoding="utf-8")).get("books") or []
    if MANUAL_PATH.is_file():
        extra = json.loads(MANUAL_PATH.read_text(encoding="utf-8")).get("books") or []
        by_id = {b["doc_id"]: b for b in books if isinstance(b, dict)}
        for item in extra:
            if isinstance(item, dict) and item.get("doc_id"):
                by_id[item["doc_id"]] = item
        books = list(by_id.values())
    return [b for b in books if isinstance(b, dict) and b.get("doc_id")]


def upload(out_dir: Path, host: str) -> None:
    root = out_dir / "reading" / "illustrations"
    remote = "/opt/acquireenglish/services/api/media/reading/illustrations"
    subprocess.run(["ssh", host, f"mkdir -p {remote}"], check=True)
    for slug_dir in sorted(root.iterdir()):
        if not slug_dir.is_dir():
            continue
        remote_slug = f"{remote}/{slug_dir.name}"
        subprocess.run(["ssh", host, f"mkdir -p {remote_slug}"], check=True)
        for path in sorted(slug_dir.iterdir()):
            if path.is_file():
                subprocess.run(
                    ["scp", str(path), f"{host}:{remote_slug}/{path.name}"], check=True
                )
                print("uploaded", slug_dir.name, path.name)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upload", action="store_true")
    parser.add_argument("--host", default="acquireenglish")
    parser.add_argument("--out", default=str(Path(".tmp_reading_illustrations")))
    parser.add_argument("--doc-id", default="", help="Only seed one catalog doc_id")
    args = parser.parse_args()
    out = Path(args.out)
    books = load_catalog()
    if args.doc_id:
        books = [b for b in books if b.get("doc_id") == args.doc_id]
    results = [seed_book(b, out) for b in books]
    index = {}
    for r in results:
        if r.get("message") == "ok":
            slug = r["slug"]
            ill_root = out / "reading" / "illustrations" / slug
            mf = ill_root / "manifest.json"
            if mf.is_file():
                payload = json.loads(mf.read_text(encoding="utf-8"))
                for alias in index_alias_ids(str(r["doc_id"])):
                    index[alias] = payload
    idx_path = out / "reading" / "illustrations" / "index.json"
    idx_path.parent.mkdir(parents=True, exist_ok=True)
    idx_path.write_text(json.dumps(index, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(results, ensure_ascii=False, indent=2))
    if args.upload:
        upload(out, args.host)
        subprocess.run(
            ["scp", str(idx_path), f"{args.host}:{remote_index_path(args.host)}"],
            check=False,
        )
        print("uploaded illustrations to ECS")
    ok = sum(1 for r in results if r.get("message") == "ok" and r.get("chapters", 0) > 0)
    return 0 if ok else 1


def remote_index_path(host: str) -> str:
    del host
    return "/opt/acquireenglish/services/api/media/reading/illustrations/index.json"


if __name__ == "__main__":
    raise SystemExit(main())