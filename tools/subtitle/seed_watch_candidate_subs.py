#!/usr/bin/env python3
"""Pull official Bilibili EN/ZH subtitles for 看看 candidates, page 1 only.

Writes the shared subtitle cache and mirrors en.srt/zh.srt to OSS
(subtitles/bilibili/<BV>/). Does not enqueue GPU jobs and does not edit
the video catalog.

  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/subtitle/seed_watch_candidate_subs.py \
      --candidates /tmp/watch_category_candidates.json \
      --status /tmp/watch_candidate_subs.json
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys
from pathlib import Path

import httpx


def _repo_api_root() -> Path:
    here = Path(__file__).resolve()
    candidates = [Path("/opt/acquireenglish/services/api")]
    try:
        candidates.insert(0, here.parents[2] / "services" / "api")
    except IndexError:
        pass
    for candidate in candidates:
        if candidate.is_dir() and (candidate / "app").is_dir():
            return candidate
    return Path("/opt/acquireenglish/services/api")


def _load_dotenv(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        raw = line.strip()
        if not raw or raw.startswith("#") or "=" not in raw:
            continue
        key, value = raw.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def _load_rows(path: Path) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, list):
        return []
    return [row for row in data if isinstance(row, dict) and str(row.get("bvid") or "").startswith("BV")]


def _load_status(path: Path) -> dict[str, dict]:
    if not path.exists():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return {}
    if not isinstance(data, dict):
        return {}
    return {str(k): v for k, v in data.items() if isinstance(v, dict)}


async def _cid(client: httpx.AsyncClient, bvid: str) -> tuple[int | None, int | None]:
    response = await client.get(
        "https://api.bilibili.com/x/web-interface/view",
        params={"bvid": bvid},
    )
    root = response.json()
    if root.get("code") != 0:
        return None, None
    data = root.get("data") or {}
    pages = data.get("pages") if isinstance(data.get("pages"), list) else []
    first = pages[0] if pages else {}
    cid = first.get("cid")
    duration = first.get("duration") or data.get("duration")
    return (int(cid) if cid else None, int(duration) if duration else None)


async def amain(args: argparse.Namespace) -> int:
    api_root = _repo_api_root()
    _load_dotenv(api_root / ".env")
    sys.path.insert(0, str(api_root))
    os.chdir(api_root)

    from app.config import settings
    from app.database import SessionLocal
    from app.link_import import _bilibili_headers, fetch_bilibili_official_subs
    from app.shared_subtitle_store import get_shared_bilibili_pack, upsert_shared_bilibili_pack

    rows = _load_rows(args.candidates)
    status = _load_status(args.status)
    cookie = (settings.bilibili_cookie or "").strip() or None
    headers = _bilibili_headers(cookie)
    print(f"candidates {len(rows)} already {len(status)}", flush=True)

    def _save() -> None:
        args.status.write_text(
            json.dumps(status, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )

    done = 0
    async with httpx.AsyncClient(headers=headers, timeout=35.0, follow_redirects=True) as client:
        async with SessionLocal() as db:
            for row in rows:
                bvid = str(row["bvid"])
                if bvid in status:
                    continue
                if args.limit and done >= args.limit:
                    break
                try:
                    pack = await get_shared_bilibili_pack(db, bvid=bvid, page=1)
                    if pack is not None and (pack.subtitle_en_srt or "").strip():
                        status[bvid] = {"result": "already", "category": row.get("category")}
                        done += 1
                        print(f"already {bvid}", flush=True)
                        if done % 20 == 0:
                            _save()
                        continue
                    cid, duration = await _cid(client, bvid)
                    await asyncio.sleep(0.25)
                    if not cid:
                        status[bvid] = {"result": "no_cid", "category": row.get("category")}
                        done += 1
                        print(f"no_cid {bvid}", flush=True)
                        continue
                    en_srt, zh_srt = await fetch_bilibili_official_subs(
                        client, bvid=bvid, cid=cid
                    )
                    await asyncio.sleep(0.2)
                    if not en_srt:
                        status[bvid] = {
                            "result": "zh_only" if zh_srt else "none",
                            "category": row.get("category"),
                        }
                        done += 1
                        print(f"{status[bvid]['result']} {bvid}", flush=True)
                        if done % 10 == 0:
                            _save()
                        continue
                    result = await upsert_shared_bilibili_pack(
                        db,
                        bvid=bvid,
                        page=1,
                        cid=cid,
                        duration_sec=duration,
                        subtitle_en_srt=en_srt,
                        subtitle_zh_srt=zh_srt,
                        title=str(row.get("title") or "") or None,
                        uploader_user_id=None,
                        source_origin="official",
                        commit=True,
                    )
                    status[bvid] = {
                        "result": "stored" if result.stored else "skipped",
                        "reason": result.reason,
                        "category": row.get("category"),
                    }
                    done += 1
                    print(
                        f"{status[bvid]['result']} {bvid} {row.get('category')} {result.reason}",
                        flush=True,
                    )
                except Exception as exc:  # noqa: BLE001
                    status[bvid] = {"result": "error", "reason": str(exc)[:180], "category": row.get("category")}
                    done += 1
                    print(f"error {bvid} {exc}", flush=True)
                    try:
                        await db.rollback()
                    except Exception:  # noqa: BLE001
                        pass
                if done % 10 == 0:
                    _save()
    _save()
    counts: dict[str, int] = {}
    for item in status.values():
        key = str(item.get("result") or "?")
        counts[key] = counts.get(key, 0) + 1
    print("COUNTS", json.dumps(counts, ensure_ascii=False), flush=True)
    return 0


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidates", type=Path, required=True)
    parser.add_argument("--status", type=Path, required=True)
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    raise SystemExit(asyncio.run(amain(args)))


if __name__ == "__main__":
    main()
