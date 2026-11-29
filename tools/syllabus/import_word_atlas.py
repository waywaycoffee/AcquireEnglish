#!/usr/bin/env python3
"""Import Word Atlas (词光) lexicon into AcquireEnglish syllabus + OSS media.

Source: https://github.com/designfuchen/word-atlas  (dataset CC BY 4.0)

Writes::
  services/api/data/syllabus/word_atlas.json
  services/api/data/syllabus/word_atlas_{a1..c2}.json   (optional CEFR splits)

Media layout on OSS / media cache::
  misc/word_atlas/img/{id}.webp
  misc/word_atlas/audio/uk/{id}.mp3
  misc/word_atlas/audio/us/{id}.mp3
  misc/word_atlas/audio/ex/{id}.mp3

Usage examples::
  python3 tools/syllabus/import_word_atlas.py --limit 40 --cdn-fallback
  python3 tools/syllabus/import_word_atlas.py --cefr A1,A2 --upload-oss
  python3 tools/syllabus/import_word_atlas.py --from-json /tmp/word-atlas.json --skip-media
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "services" / "api" / "data" / "syllabus"
CACHE = REPO / "tmp" / "word_atlas_cache"

RAW_JSON = (
    "https://raw.githubusercontent.com/designfuchen/word-atlas/main/data/word-atlas.json"
)
RAW_CSV = (
    "https://raw.githubusercontent.com/designfuchen/word-atlas/main/data/word-atlas.csv"
)
CDN_BASE = "https://0xlei.tech/words/atlas"
GH_PUBLIC = (
    "https://raw.githubusercontent.com/designfuchen/word-atlas/main/public/atlas"
)

DISCLAIMER = (
    "Word Atlas contributors — CC BY 4.0 "
    "(https://creativecommons.org/licenses/by/4.0/). "
    "非官方雅思词表；插画/录音为 AI 生成素材。署名保留。"
)

UA = "AcquireEnglish-WordAtlasImport/1.0"


def _http_get(url: str, *, timeout: int = 60) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def _download_file(url: str, dest: Path, *, force: bool = False) -> bool:
    if dest.is_file() and dest.stat().st_size > 0 and not force:
        return True
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    try:
        data = _http_get(url)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        print(f"  ! download fail {url}: {exc}", file=sys.stderr)
        return False
    if not data:
        return False
    tmp.write_bytes(data)
    tmp.replace(dest)
    return True


def load_entries(path: Path | None) -> list[dict]:
    if path is not None:
        raw = path.read_bytes()
        if path.suffix.lower() == ".csv":
            return _parse_csv(raw.decode("utf-8", errors="replace"))
        data = json.loads(raw)
        if not isinstance(data, list):
            raise SystemExit("JSON must be a list of entries")
        return data

    cache_json = CACHE / "word-atlas.json"
    print(f"==> fetch {RAW_JSON}")
    if not _download_file(RAW_JSON, cache_json):
        raise SystemExit("failed to download word-atlas.json")
    return json.loads(cache_json.read_text(encoding="utf-8"))


def _parse_csv(text: str) -> list[dict]:
    reader = csv.DictReader(text.splitlines())
    out: list[dict] = []
    for row in reader:
        word = (row.get("word") or "").strip()
        if not word:
            continue
        gloss = (row.get("meanings_zh") or "").strip()
        # "n. 图书馆；藏书室 | n. 资料库" → first sense zh without pos
        first = gloss.split("|")[0].strip()
        first = first.split(" ", 1)[-1] if first[:2].endswith(".") else first
        ex1 = (row.get("example1_en") or "").strip()
        ex1zh = (row.get("example1_zh") or "").strip()
        out.append(
            {
                "id": (row.get("id") or word).strip().lower(),
                "w": word,
                "uk": (row.get("ipa_uk") or "").strip(),
                "us": (row.get("ipa_us") or "").strip(),
                "senses": [{"pos": "", "zh": first, "en": ""}],
                "ex": [{"en": ex1, "zh": ex1zh}] if ex1 else [],
                "cefr": (row.get("cefr") or "").strip(),
                "topic": (row.get("topic") or "").strip(),
            }
        )
    return out


def gloss_of(entry: dict) -> str:
    senses = entry.get("senses") or []
    parts: list[str] = []
    for sense in senses:
        if not isinstance(sense, dict):
            continue
        zh = str(sense.get("zh") or "").strip()
        if zh:
            parts.append(zh)
    if parts:
        return "；".join(parts)[:120]
    return ""


def example_of(entry: dict) -> tuple[str, str]:
    ex = entry.get("ex") or []
    if not ex or not isinstance(ex[0], dict):
        return "", ""
    return str(ex[0].get("en") or "").strip(), str(ex[0].get("zh") or "").strip()


def media_urls(entry_id: str, *, cdn_fallback: bool) -> dict[str, str]:
    """Upstream URLs used before / instead of OSS."""
    base = CDN_BASE if cdn_fallback else GH_PUBLIC
    return {
        "image": f"{base}/img/{entry_id}.webp",
        "audioUk": f"{base}/audio/uk/{entry_id}.mp3",
        "audioUs": f"{base}/audio/us/{entry_id}.mp3",
        "audioEx": f"{base}/audio/ex/{entry_id}.mp3",
    }


def _load_oss():
    """Optional OSS helpers from services/api (needs OSS_* in env / .env)."""
    api_root = REPO / "services" / "api"
    env_path = api_root / ".env"
    if env_path.is_file():
        for line in env_path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, val = line.partition("=")
            key = key.strip()
            val = val.strip().strip("'").strip('"')
            os.environ.setdefault(key, val)
    sys.path.insert(0, str(api_root))
    from app.services import oss_storage  # type: ignore

    return oss_storage


def upload_bytes(oss_storage, relative: str, data: bytes) -> str | None:
    if not oss_storage.oss_configured():
        return None
    local = CACHE / "oss_mirror" / relative
    local.parent.mkdir(parents=True, exist_ok=True)
    local.write_bytes(data)
    oss_storage.persist_bytes(relative, data, local_path=local)
    return oss_storage.public_url_for_relative(relative)


def fetch_and_store(
    *,
    entry_id: str,
    kind: str,
    rel_path: str,
    upstream: str,
    upload_oss: bool,
    oss_storage,
) -> str:
    """Download media; optionally upload to OSS; return public URL.

    ``rel_path`` is cache-relative under ``misc/word_atlas/...``.
    """
    local = CACHE / "media" / rel_path
    mapped = rel_path
    if mapped.startswith("misc/word_atlas/"):
        mapped = mapped[len("misc/word_atlas/") :]
    ok = _download_file(upstream, local)
    if not ok:
        alt = f"{GH_PUBLIC}/{mapped}"
        if alt != upstream:
            ok = _download_file(alt, local)
        if not ok:
            return ""
    data = local.read_bytes()
    if upload_oss and oss_storage is not None:
        # Mirror to OSS for our own CDN/migration; syllabus JSON keeps a
        # stable absolute URL. Prefer OSS_PUBLIC_BASE unsigned key when the
        # bucket is public-read; otherwise keep the upstream CDN URL (signed
        # OSS URLs expire and must not be baked into word books).
        uploaded = upload_bytes(oss_storage, f"misc/word_atlas/{mapped}", data)
        public_base = (os.environ.get("OSS_PUBLIC_BASE") or "").rstrip("/")
        public_read = (os.environ.get("OSS_PUBLIC_READ") or "").strip() in {
            "1",
            "true",
            "True",
            "yes",
        }
        prefix = (os.environ.get("OSS_KEY_PREFIX") or "media").strip().strip("/")
        if uploaded and public_base and public_read:
            return f"{public_base}/{prefix}/misc/word_atlas/{mapped}"
        # Fall through to stable upstream CDN for app playback.
    return upstream


def to_syllabus_word(
    entry: dict,
    *,
    media: dict[str, str],
) -> dict:
    wid = str(entry.get("id") or entry.get("w") or "").strip().lower()
    word = str(entry.get("w") or wid).strip()
    ex_en, ex_zh = example_of(entry)
    return {
        "word": word.lower(),
        "gloss": gloss_of(entry),
        "ipa": str(entry.get("uk") or entry.get("us") or "").strip(),
        "cefr": str(entry.get("cefr") or "").strip().upper(),
        "topic": str(entry.get("topic") or "").strip(),
        "example": ex_en,
        "exampleZh": ex_zh,
        "image": media.get("image") or "",
        "audioUk": media.get("audioUk") or "",
        "audioUs": media.get("audioUs") or "",
        "audioEx": media.get("audioEx") or "",
        "_id": wid,
    }


def build_book(
    book_id: str,
    title: str,
    tag: str,
    words: list[dict],
) -> dict:
    clean = []
    for w in words:
        row = {k: v for k, v in w.items() if not k.startswith("_") and v}
        if row.get("word"):
            clean.append(row)
    return {
        "id": book_id,
        "title": title,
        "kind": "word",
        "examTag": tag,
        "disclaimer": DISCLAIMER,
        "words": clean,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-json", type=Path, default=None)
    parser.add_argument("--from-csv", type=Path, default=None)
    parser.add_argument("--limit", type=int, default=0, help="Cap entries (0=all)")
    parser.add_argument("--cefr", default="", help="Comma filter e.g. A1,A2")
    parser.add_argument("--topics", default="", help="Comma filter e.g. education,daily")
    parser.add_argument("--skip-media", action="store_true", help="Text-only syllabus")
    parser.add_argument(
        "--cdn-fallback",
        action="store_true",
        help="Write 0xlei.tech / GitHub media URLs without downloading",
    )
    parser.add_argument(
        "--upload-oss",
        action="store_true",
        help="Download media and upload to Aliyun OSS (needs OSS_* env)",
    )
    parser.add_argument(
        "--split-cefr",
        action="store_true",
        default=True,
        help="Also write word_atlas_{cefr}.json books (default on)",
    )
    parser.add_argument("--no-split-cefr", action="store_true")
    parser.add_argument("--sleep", type=float, default=0.02, help="Throttle downloads")
    args = parser.parse_args()

    src = args.from_json or args.from_csv
    entries = load_entries(src)
    cefr_filter = {x.strip().upper() for x in args.cefr.split(",") if x.strip()}
    topic_filter = {x.strip().lower() for x in args.topics.split(",") if x.strip()}

    filtered: list[dict] = []
    for entry in entries:
        cefr = str(entry.get("cefr") or "").strip().upper()
        topic = str(entry.get("topic") or "").strip().lower()
        if cefr_filter and cefr not in cefr_filter:
            continue
        if topic_filter and topic not in topic_filter:
            continue
        filtered.append(entry)
        if args.limit and len(filtered) >= args.limit:
            break

    print(f"==> selected {len(filtered)} / {len(entries)} entries")
    oss_storage = None
    if args.upload_oss:
        try:
            oss_storage = _load_oss()
            if not oss_storage.oss_configured():
                print("! OSS not configured; falling back to CDN URLs", file=sys.stderr)
                args.cdn_fallback = True
                args.upload_oss = False
            else:
                print("==> OSS configured — will upload media")
        except Exception as exc:  # noqa: BLE001
            print(f"! OSS import failed ({exc}); CDN fallback", file=sys.stderr)
            args.cdn_fallback = True
            args.upload_oss = False

    words: list[dict] = []
    for i, entry in enumerate(filtered, 1):
        eid = str(entry.get("id") or entry.get("w") or "").strip().lower()
        if not eid:
            continue
        media: dict[str, str] = {}
        if not args.skip_media:
            upstream = media_urls(eid, cdn_fallback=True)
            if args.cdn_fallback and not args.upload_oss:
                media = upstream
            else:
                kind_rel = (
                    ("image", f"img/{eid}.webp", upstream["image"]),
                    ("audioUk", f"audio/uk/{eid}.mp3", upstream["audioUk"]),
                    ("audioUs", f"audio/us/{eid}.mp3", upstream["audioUs"]),
                    ("audioEx", f"audio/ex/{eid}.mp3", upstream["audioEx"]),
                )
                for kind, rel, src in kind_rel:
                    url = fetch_and_store(
                        entry_id=eid,
                        kind=kind,
                        rel_path=f"misc/word_atlas/{rel}",
                        upstream=src,
                        upload_oss=args.upload_oss,
                        oss_storage=oss_storage,
                    )
                    if url:
                        media[kind] = url
                    if args.sleep:
                        time.sleep(args.sleep)
        row = to_syllabus_word(entry, media=media)
        words.append(row)
        if i % 200 == 0 or i == len(filtered):
            print(f"  … {i}/{len(filtered)}")

    OUT.mkdir(parents=True, exist_ok=True)
    main_book = build_book(
        "word_atlas",
        "词光 Word Atlas",
        "ATLAS",
        words,
    )
    main_path = OUT / "word_atlas.json"
    main_path.write_text(
        json.dumps(main_book, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"wrote {len(main_book['words']):4d} -> {main_path.relative_to(REPO)}")

    if args.split_cefr and not args.no_split_cefr:
        by_cefr: dict[str, list[dict]] = {}
        for w in words:
            level = (w.get("cefr") or "XX").upper()
            by_cefr.setdefault(level, []).append(w)
        for level, group in sorted(by_cefr.items()):
            if level == "XX" or not group:
                continue
            bid = f"word_atlas_{level.lower()}"
            book = build_book(
                bid,
                f"词光 Word Atlas · {level}",
                f"ATLAS-{level}",
                group,
            )
            path = OUT / f"{bid}.json"
            path.write_text(
                json.dumps(book, ensure_ascii=False, separators=(",", ":")),
                encoding="utf-8",
            )
            print(f"wrote {len(book['words']):4d} -> {path.relative_to(REPO)}")


if __name__ == "__main__":
    main()
