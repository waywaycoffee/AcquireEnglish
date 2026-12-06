#!/usr/bin/env python3
"""Stream published netdisk-series MP4s from OpenList → Aliyun OSS.

Keeps ``user_link_courses.watch_url`` as the OpenList path (OpenList fallback
+ sidecars). Playback prefers OSS via ``course/{slug}/{nn}/video.mp4`` once
objects exist (see ``published_series.oss_video_url_for_episode``).

Usage (API host)::

    cd /opt/acquireenglish/services/api
    PYTHONPATH=. .venv/bin/python scripts/migrate_published_series_videos_to_oss.py \\
      --slug minecraft-easy-english --skip-existing

Idempotent: ``--skip-existing`` skips keys whose OSS size already matches the
OpenList source size (or any size > 0 when OpenList size is unknown).
Local staging files are deleted after a verified upload (disk is tight).
"""

from __future__ import annotations

import argparse
import asyncio
import json
import sys
import time
from pathlib import Path

import httpx

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from sqlalchemy import select  # noqa: E402

from app.database import SessionLocal  # noqa: E402
from app.models import PublishedNetdiskSeries, UserLinkCourse  # noqa: E402
from app.services import oss_storage  # noqa: E402
from app.services.content_media import media_cache_root  # noqa: E402
from app.services.openlist_client import OpenListClient, OpenListError  # noqa: E402
from app.services.published_series import (  # noqa: E402
    mark_oss_ready,
    published_episode_video_relative,
)


def _log(msg: str, *, log_path: Path | None = None) -> None:
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}"
    print(line, flush=True)
    if log_path is not None:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        with log_path.open("a", encoding="utf-8") as fh:
            fh.write(line + "\n")


async def _download_to_file(
    url: str,
    dest: Path,
    *,
    expected_size: int | None,
    log_path: Path | None,
) -> int:
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_suffix(dest.suffix + ".part")
    if part.exists():
        part.unlink()
    headers = {"User-Agent": "pan.baidu.com"}
    timeout = httpx.Timeout(connect=60.0, read=600.0, write=120.0, pool=60.0)
    written = 0
    last_report = time.time()
    async with httpx.AsyncClient(
        follow_redirects=True, timeout=timeout, headers=headers
    ) as client:
        async with client.stream("GET", url) as resp:
            if resp.status_code >= 400:
                raise RuntimeError(f"download HTTP {resp.status_code}")
            cl = resp.headers.get("content-length")
            if cl and cl.isdigit() and expected_size and int(cl) != expected_size:
                _log(
                    f"warn content-length {cl} != openlist size {expected_size}",
                    log_path=log_path,
                )
            with part.open("wb") as fh:
                async for chunk in resp.aiter_bytes(1024 * 1024):
                    fh.write(chunk)
                    written += len(chunk)
                    now = time.time()
                    if now - last_report >= 20:
                        mb = written / (1024 * 1024)
                        _log(f"  … downloaded {mb:.1f} MiB", log_path=log_path)
                        last_report = now
    part.replace(dest)
    return written


async def _migrate_one(
    row: UserLinkCourse,
    *,
    slug: str,
    skip_existing: bool,
    dry_run: bool,
    keep_local: bool,
    log_path: Path | None,
    client: OpenListClient,
) -> tuple[str, int]:
    """Returns (status, bytes) where status is ok|skip|fail."""
    idx = int(row.episode_index or 0)
    if idx <= 0:
        return "fail", 0
    rel = published_episode_video_relative(slug, idx)
    path = (row.watch_url or "").strip()
    if not path.startswith("/"):
        _log(f"[{idx:02d}] bad watch_url id={row.id}", log_path=log_path)
        return "fail", 0

    meta: dict = {}
    last_ol: Exception | None = None
    for attempt in range(1, 4):
        try:
            meta = await client.fs_get(path)
            last_ol = None
            break
        except (OpenListError, httpx.HTTPError, TimeoutError) as exc:
            last_ol = exc
            _log(
                f"[{idx:02d}] openlist fs_get failed attempt={attempt}/3: {exc}",
                log_path=log_path,
            )
            await asyncio.sleep(min(20, 5 * attempt))
    if last_ol is not None or not meta:
        _log(f"[{idx:02d}] openlist fs_get gave up", log_path=log_path)
        return "fail", 0
    src_size = int(meta.get("size") or 0)
    raw_url = str(meta.get("raw_url") or "").strip()
    if not raw_url:
        from app.services.openlist_client import public_raw_url

        raw_url = public_raw_url(path)

    existing = oss_storage.object_content_length(rel)
    if skip_existing and existing is not None and existing > 0:
        if src_size <= 0 or existing == src_size:
            try:
                mark_oss_ready(slug, idx, existing)
            except Exception as exc:  # noqa: BLE001
                _log(f"[{idx:02d}] warn manifest: {exc}", log_path=log_path)
            _log(
                f"[{idx:02d}] skip existing {rel} ({existing} B)",
                log_path=log_path,
            )
            return "skip", existing
        _log(
            f"[{idx:02d}] size mismatch oss={existing} src={src_size}; re-upload",
            log_path=log_path,
        )

    if dry_run:
        _log(
            f"[{idx:02d}] would upload → {oss_storage.object_key_for_relative(rel)} "
            f"(src={src_size} B)",
            log_path=log_path,
        )
        return "ok", src_size

    local = media_cache_root() / rel
    got = 0
    if local.is_file() and src_size > 0 and local.stat().st_size == src_size:
        got = src_size
        _log(
            f"[{idx:02d}] reuse local staging {local} ({got} B)",
            log_path=log_path,
        )
    else:
        _log(
            f"[{idx:02d}] download id={row.id} → {local} (src={src_size} B)",
            log_path=log_path,
        )
        try:
            got = await _download_to_file(
                raw_url, local, expected_size=src_size or None, log_path=log_path
            )
        except Exception as exc:  # noqa: BLE001
            _log(f"[{idx:02d}] download failed: {exc}", log_path=log_path)
            local.unlink(missing_ok=True)
            local.with_suffix(local.suffix + ".part").unlink(missing_ok=True)
            return "fail", 0

        if got <= 0 or (src_size > 0 and got != src_size):
            _log(
                f"[{idx:02d}] download size mismatch got={got} expected={src_size}",
                log_path=log_path,
            )
            local.unlink(missing_ok=True)
            return "fail", 0

    key = ""
    oss_size = 0
    last_exc: Exception | None = None
    for attempt in range(1, 4):
        _log(
            f"[{idx:02d}] upload OSS {rel} ({got} B) attempt={attempt}/3",
            log_path=log_path,
        )
        try:
            oss_storage.clear_bucket_cache()
            key = oss_storage.put_file(rel, local, content_type="video/mp4")
            oss_size = oss_storage.object_content_length(rel) or 0
            if oss_size <= 0 or oss_size != got:
                raise RuntimeError(f"OSS verify failed key={key} size={oss_size}")
            last_exc = None
            break
        except Exception as exc:  # noqa: BLE001
            last_exc = exc
            _log(f"[{idx:02d}] upload failed attempt={attempt}: {exc}", log_path=log_path)
            await asyncio.sleep(min(30, 5 * attempt))
    if last_exc is not None:
        # Keep staging file so a later --skip-existing run can retry upload
        # without re-downloading from OpenList/Baidu.
        _log(f"[{idx:02d}] keeping local staging for retry: {local}", log_path=log_path)
        return "fail", 0

    try:
        mark_oss_ready(slug, idx, oss_size)
    except Exception as exc:  # noqa: BLE001
        _log(f"[{idx:02d}] warn manifest: {exc}", log_path=log_path)

    if not keep_local:
        local.unlink(missing_ok=True)
        # prune empty episode dirs when possible
        try:
            local.parent.rmdir()
        except OSError:
            pass

    _log(f"[{idx:02d}] ok {key} ({oss_size} B)", log_path=log_path)
    return "ok", oss_size


async def run(args: argparse.Namespace) -> int:
    if not oss_storage.oss_configured():
        print("OSS is not configured", file=sys.stderr)
        return 2

    log_path = Path(args.log) if args.log else None
    slug = args.slug.strip().lower()

    async with SessionLocal() as db:
        pub_res = await db.execute(
            select(PublishedNetdiskSeries).where(
                PublishedNetdiskSeries.slug == slug,
                PublishedNetdiskSeries.status == "published",
            )
        )
        pub = pub_res.scalar_one_or_none()
        if pub is None:
            print(f"published series not found: {slug}", file=sys.stderr)
            return 2
        rows_res = await db.execute(
            select(UserLinkCourse)
            .where(
                UserLinkCourse.user_id == pub.publisher_user_id,
                UserLinkCourse.series_key == pub.series_key,
            )
            .order_by(UserLinkCourse.episode_index, UserLinkCourse.id)
        )
        rows = list(rows_res.scalars().all())

    if not rows:
        print("no episodes", file=sys.stderr)
        return 2

    if args.only_episode:
        rows = [r for r in rows if int(r.episode_index or 0) == args.only_episode]
        if not rows:
            print(f"episode {args.only_episode} not found", file=sys.stderr)
            return 2

    _log(
        f"start slug={slug} episodes={len(rows)} skip_existing={args.skip_existing} "
        f"dry_run={args.dry_run} keep_local={args.keep_local}",
        log_path=log_path,
    )
    client = OpenListClient()
    ok = skip = fail = 0
    total_bytes = 0
    t0 = time.time()
    for i, row in enumerate(rows, start=1):
        _log(
            f"--- {i}/{len(rows)} ep={row.episode_index} id={row.id} ---",
            log_path=log_path,
        )
        try:
            status, nbytes = await _migrate_one(
                row,
                slug=slug,
                skip_existing=args.skip_existing,
                dry_run=args.dry_run,
                keep_local=args.keep_local,
                log_path=log_path,
                client=client,
            )
        except Exception as exc:  # noqa: BLE001 — keep going through 49 eps
            _log(
                f"[{row.episode_index}] UNCAUGHT {type(exc).__name__}: {exc}",
                log_path=log_path,
            )
            status, nbytes = "fail", 0
        if status == "ok":
            ok += 1
            total_bytes += nbytes
        elif status == "skip":
            skip += 1
            total_bytes += nbytes
        else:
            fail += 1
        # Drop page cache pressure between multi-hundred-MB transfers.
        await asyncio.sleep(1)

    summary = {
        "slug": slug,
        "ok": ok,
        "skip": skip,
        "fail": fail,
        "total_bytes": total_bytes,
        "elapsed_sec": round(time.time() - t0, 1),
    }
    _log(f"DONE {json.dumps(summary, ensure_ascii=False)}", log_path=log_path)
    return 0 if fail == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--slug", required=True, help="published_netdisk_series.slug")
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument(
        "--keep-local",
        action="store_true",
        help="Keep staging file under media_cache_dir after upload",
    )
    parser.add_argument("--only-episode", type=int, default=0)
    parser.add_argument(
        "--log",
        default="/var/tmp/ae-media-migrate/minecraft-easy-english.log",
        help="Append progress log path",
    )
    args = parser.parse_args()
    return asyncio.run(run(args))


if __name__ == "__main__":
    raise SystemExit(main())
