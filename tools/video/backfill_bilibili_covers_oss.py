#!/usr/bin/env python3
"""Upload missing Bilibili posters to OSS at covers/bilibili/{bvid}.jpg.

Run on the ECS API host (mainland egress + OSS creds in services/api/.env):

  cd /opt/acquireenglish/services/api
  .venv/bin/python /tmp/backfill_bilibili_covers_oss.py [--dry-run] [--limit N]

Reads data/video_classified_catalog.json; for Bilibili rows whose cover_rel
object is absent, uses cover_url when present, else the public view API.
Catalog JSON is not rewritten — the feed already serves cover_rel via
oss-redirect once the object exists.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.request
from pathlib import Path

API_ROOT = Path(os.environ.get("AE_API_ROOT", "/opt/acquireenglish/services/api"))
sys.path.insert(0, str(API_ROOT))

from app.services import oss_storage  # noqa: E402

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36"
)
MOBILE_UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
)


def _get(url: str, *, cookie: str = "") -> bytes:
    headers = {"User-Agent": UA, "Referer": "https://www.bilibili.com/"}
    if cookie:
        headers["Cookie"] = cookie
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read()


def _anon_cookie() -> str:
    try:
        raw = _get("https://api.bilibili.com/x/frontend/finger/spi")
        data = json.loads(raw.decode("utf-8")).get("data") or {}
        b3, b4 = str(data.get("b_3") or ""), str(data.get("b_4") or "")
        if b3:
            return f"buvid3={b3}; buvid4={b4}"
    except Exception as exc:  # noqa: BLE001
        print(f"spi failed: {exc}")
    return ""


_OG_IMAGE = re.compile(r'og:image"\s+content="([^"]+)"')


def _pic_from_mobile_page(bvid: str) -> str:
    # Desktop page + view API answer 412 from datacenter IPs; the mobile page does not.
    req = urllib.request.Request(
        f"https://m.bilibili.com/video/{bvid}",
        headers={"User-Agent": MOBILE_UA, "Referer": "https://m.bilibili.com/"},
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        html = resp.read().decode("utf-8", "replace")
    m = _OG_IMAGE.search(html)
    return m.group(1).split("@", 1)[0] if m else ""


def _pic_for(bvid: str, cookie: str) -> str:
    try:
        raw = _get(
            f"https://api.bilibili.com/x/web-interface/view?bvid={bvid}",
            cookie=cookie,
        )
        data = json.loads(raw.decode("utf-8")).get("data") or {}
        pic = str(data.get("pic") or "").strip()
        if pic:
            return pic
    except Exception:  # noqa: BLE001
        pass
    return _pic_from_mobile_page(bvid)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    if not oss_storage.oss_configured():
        print("OSS not configured", file=sys.stderr)
        return 2
    cookie = os.environ.get("BILIBILI_COOKIE", "").strip() or _anon_cookie()
    catalog = json.loads(
        (API_ROOT / "data" / "video_classified_catalog.json").read_text("utf-8")
    )
    rows = [
        r
        for r in catalog.get("items") or []
        if str(r.get("source_type") or "") == "bilibili"
        and str(r.get("external_id") or "").startswith("BV")
    ]
    done = skipped = failed = 0
    for row in rows:
        if args.limit and done >= args.limit:
            break
        bvid = str(row["external_id"]).strip()
        rel = str(row.get("cover_rel") or f"covers/bilibili/{bvid}.jpg").strip()
        if oss_storage.object_exists(rel):
            skipped += 1
            continue
        try:
            pic = str(row.get("cover_url") or "").strip() or _pic_for(bvid, cookie)
            if not pic:
                raise RuntimeError("no pic")
            if pic.startswith("//"):
                pic = "https:" + pic
            pic = pic.replace("http://", "https://", 1)
            if args.dry_run:
                print(f"would upload {rel} <- {pic}")
            else:
                img = _get(pic)
                if len(img) < 512:
                    raise RuntimeError(f"tiny image {len(img)}B")
                oss_storage.put_bytes(rel, img, content_type="image/jpeg")
                print(f"ok {rel} {len(img)}B")
            done += 1
        except Exception as exc:  # noqa: BLE001
            failed += 1
            print(f"fail {bvid}: {exc}")
        time.sleep(1.5)
    print(f"done={done} skipped={skipped} failed={failed}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
