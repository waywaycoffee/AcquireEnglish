#!/usr/bin/env python3
"""Run ON ECS: backfill missing catalog covers into OSS (covers/…).

Per ready item with no usable cover_url:
  • bilibili  → B站 view API pic → download → OSS
  • oss video → ffmpeg one frame from signed OSS URL → OSS
Writes a JSON map {item_id: cover_rel} (does NOT edit the catalog).

Usage (ECS):
  cd /opt/acquireenglish/services/api && PYTHONPATH=. .venv/bin/python \
      /tmp/backfill_catalog_covers.py --out /tmp/cover_map.json [--limit N]
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import tempfile
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from app.services import oss_storage

CATALOG = Path("/opt/acquireenglish/services/api/data/video_classified_catalog.json")
UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
)


def _bili_cookie() -> str:
    env = Path("/opt/acquireenglish/services/api/.env")
    if not env.is_file():
        return ""
    for line in env.read_text(encoding="utf-8", errors="ignore").splitlines():
        if line.startswith("BILIBILI_COOKIE="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    return ""


_COOKIE = _bili_cookie()


def http_get(url: str, *, referer: str | None = None, timeout: int = 25) -> bytes:
    headers = {"User-Agent": UA}
    if referer:
        headers["Referer"] = referer
    if _COOKIE and "api.bilibili.com" in url:
        headers["Cookie"] = _COOKIE
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def bili_pic(bvid: str) -> str:
    import time

    last: Exception | None = None
    for attempt in range(4):
        try:
            raw = http_get(
                f"https://api.bilibili.com/x/web-interface/view?bvid={bvid}",
                referer="https://www.bilibili.com",
            )
            break
        except Exception as exc:  # noqa: BLE001
            last = exc
            time.sleep(1.5 * (attempt + 1))
    else:
        raise RuntimeError(f"view api failed: {last}")
    data = json.loads(raw)
    pic = ((data.get("data") or {}).get("pic") or "").strip()
    if not pic:
        raise RuntimeError(f"no pic: {data.get('message')}")
    if pic.startswith("//"):
        pic = "https:" + pic
    return pic.replace("http://", "https://", 1)


def frame_from_oss(video_rel: str, duration: int | None) -> bytes:
    url = oss_storage.public_url_for_relative(video_rel)
    if not url:
        raise RuntimeError("no signed url")
    t = 6
    if duration and duration > 60:
        t = min(25, max(6, int(duration * 0.08)))
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / "c.jpg"
        subprocess.run(
            [
                "ffmpeg", "-y", "-loglevel", "error", "-ss", str(t), "-i", url,
                "-frames:v", "1", "-vf", "scale=640:-2", "-q:v", "4", str(out),
            ],
            check=True,
            timeout=120,
        )
        data = out.read_bytes()
    if len(data) < 2000:
        raise RuntimeError("frame too small")
    return data


def safe(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "-", s).strip("-")[:120]


def work(it: dict) -> tuple[str, str | None, str | None]:
    iid = it["id"]
    try:
        if it.get("source_type") == "bilibili":
            bvid = str(it.get("external_id") or "")
            rel = (it.get("cover_rel") or "").strip() or f"covers/bilibili/{bvid}.jpg"
            url = (it.get("cover_url") or "").strip().replace("http://", "https://", 1)
            try:
                data = http_get(url, referer="https://www.bilibili.com") if url else b""
            except Exception:  # noqa: BLE001
                data = b""
            if len(data) < 2000:
                data = http_get(bili_pic(bvid), referer="https://www.bilibili.com")
        else:
            if not it.get("video_rel"):
                return iid, None, "no video_rel"
            rel = f"covers/oss/{safe(iid)}.jpg"
            if oss_storage.object_exists(rel):
                return iid, rel, None
            data = frame_from_oss(str(it["video_rel"]), it.get("duration_sec"))
        if len(data) < 2000:
            return iid, None, "image too small"
        oss_storage.put_bytes(rel, data, content_type="image/jpeg")
        return iid, rel, None
    except Exception as exc:  # noqa: BLE001
        return iid, None, f"{type(exc).__name__}: {str(exc)[:160]}"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=Path("/tmp/cover_map.json"))
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--workers", type=int, default=4)
    args = ap.parse_args()

    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    todo = []
    for it in cat["items"]:
        if it.get("catalog_ready") is False:
            continue
        if (it.get("cover_url") or "").strip():
            continue
        rel = (it.get("cover_rel") or "").strip()
        if rel and oss_storage.object_exists(rel):
            continue
        todo.append(it)
    if args.limit:
        todo = todo[: args.limit]
    print("todo", len(todo), flush=True)

    done: dict[str, str] = {}
    fails: dict[str, str] = {}
    with ThreadPoolExecutor(args.workers) as ex:
        for iid, rel, err in ex.map(work, todo):
            if rel:
                done[iid] = rel
            else:
                fails[iid] = err or "?"
            if (len(done) + len(fails)) % 20 == 0:
                print("progress", len(done), len(fails), flush=True)
    args.out.write_text(
        json.dumps({"ok": done, "fail": fails}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print("done ok", len(done), "fail", len(fails), flush=True)
    for k, v in list(fails.items())[:15]:
        print("FAIL", k, v)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
