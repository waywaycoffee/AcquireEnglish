#!/usr/bin/env python3
"""Cut short highlight clips from OpenList → upload to OSS (idempotent).

Reads window definitions from ``data/drama_highlights.json``. Run on API host::

    cd /opt/acquireenglish/services/api
    PYTHONPATH=. .venv/bin/python scripts/ingest_drama_highlight_clips.py \\
      --series desperate-housewives --skip-existing

    # Friends (no sidecar softsub on disk — video cut only; WhisperX later):
    PYTHONPATH=. .venv/bin/python scripts/ingest_drama_highlight_clips.py \\
      --series friends --skip-existing --allow-missing-subs

Only processes clips listed in the manifest; does not upload full seasons.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import re
import subprocess
import sys
import time
from pathlib import Path

import httpx

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from app.services import oss_storage  # noqa: E402
from app.services.drama_highlights import catalog_path  # noqa: E402
from app.services.openlist_client import OpenListClient, OpenListError  # noqa: E402

_DH_S01_BASE = (
    "/ae-u44-baidu/历史电视剧/7.绝望的主妇1-8/"
    "绝望的主妇视频文件/中英，纯英，无字幕三种字幕可切换版本/S01"
)
_FRIENDS_SE01_BASE = "/ae-u44-baidu/历史电视剧/L-老友记/【中英字幕版】/SE01"

# Default OpenList layouts per series_slug (overridable via --openlist-base
# or catalog ``openlist_bases``).
_SERIES_LAYOUTS: dict[str, dict[str, str]] = {
    "desperate-housewives": {
        "base": _DH_S01_BASE,
        "video": "{base}/{ep}.mkv",
        "en": "{base}/{ep}.eng.srt",
        "zh": "{base}/{ep}.srt",
    },
    "friends": {
        "base": _FRIENDS_SE01_BASE,
        # 1080P.SE01.01.mkv — hardsub / no softsub tracks; use --allow-missing-subs
        "video": "{base}/1080P.SE{season:02d}.{episode:02d}.mkv",
        "en": "",
        "zh": "",
    },
}


def _log(msg: str) -> None:
    print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}", flush=True)


def _parse_episode_label(label: str) -> tuple[int, int, str]:
    ep = (label or "").strip().upper()
    m = re.fullmatch(r"S(\d{2})E(\d{2})", ep)
    if not m:
        raise ValueError(f"unsupported episode label {label!r} (want SxxEyy)")
    season, episode = int(m.group(1)), int(m.group(2))
    return season, episode, ep


def _episode_openlist_paths(
    label: str,
    *,
    series_slug: str,
    openlist_base: str | None = None,
) -> tuple[str, str | None, str | None]:
    """Return (video, en_srt|None, zh_srt|None) OpenList paths."""
    season, episode, ep = _parse_episode_label(label)
    slug = (series_slug or "").strip().lower()
    layout = dict(_SERIES_LAYOUTS.get(slug) or {})
    if not layout:
        raise ValueError(
            f"no OpenList layout for series {slug!r}; "
            "add to _SERIES_LAYOUTS or pass paths via clip openlist_* fields"
        )
    base = (openlist_base or layout.get("base") or "").rstrip("/")
    if not base:
        raise ValueError(f"openlist base missing for {slug}")
    fmt = {
        "base": base,
        "ep": ep,
        "season": season,
        "episode": episode,
    }
    video = str(layout.get("video") or "{base}/{ep}.mkv").format(**fmt)
    en_tmpl = str(layout.get("en") or "").strip()
    zh_tmpl = str(layout.get("zh") or "").strip()
    en = en_tmpl.format(**fmt) if en_tmpl else None
    zh = zh_tmpl.format(**fmt) if zh_tmpl else None
    return video, en, zh


def _parse_srt_cues(text: str) -> list[tuple[int, int, str]]:
    text = text.lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
    cues: list[tuple[int, int, str]] = []
    for block in re.split(r"\n\n+", text.strip()):
        lines = [ln.strip() for ln in block.split("\n") if ln.strip()]
        if len(lines) < 2:
            continue
        idx = 1 if re.fullmatch(r"\d+", lines[0]) else 0
        if idx >= len(lines) or "-->" not in lines[idx]:
            continue
        m = re.match(
            r"(\d{2}):(\d{2}):(\d{2}),(\d{3})\s*-->\s*"
            r"(\d{2}):(\d{2}):(\d{2}),(\d{3})",
            lines[idx],
        )
        if not m:
            continue

        def _ts(h: int, mi: int, s: int, ms: int) -> int:
            return ((h * 60 + mi) * 60 + s) * 1000 + ms

        start = _ts(*map(int, m.groups()[:4]))
        end = _ts(*map(int, m.groups()[4:]))
        body = " ".join(lines[idx + 1 :]).strip()
        if body and not body.startswith("{\\an"):
            cues.append((start, end, body))
    return cues


def _format_ts(ms: int) -> str:
    ms = max(0, int(ms))
    h = ms // 3_600_000
    ms %= 3_600_000
    mi = ms // 60_000
    ms %= 60_000
    s = ms // 1000
    ms %= 1000
    return f"{h:02d}:{mi:02d}:{s:02d},{ms:03d}"


def slice_srt(cues: list[tuple[int, int, str]], start_ms: int, end_ms: int) -> str:
    out: list[str] = []
    n = 1
    for st, en, txt in cues:
        if en <= start_ms or st >= end_ms:
            continue
        out_st = max(0, st - start_ms)
        out_en = max(out_st + 40, min(end_ms - start_ms, en - start_ms))
        out.append(f"{n}\n{_format_ts(out_st)} --> {_format_ts(out_en)}\n{txt}\n")
        n += 1
    return "".join(out)


async def _download_mkv(
    client: OpenListClient,
    openlist_path: str,
    dest: Path,
) -> None:
    meta = await client.fs_get(openlist_path)
    want = int(meta.get("size") or 0)
    if dest.is_file():
        got = dest.stat().st_size
        if want <= 0 or got == want:
            _log(f"reuse cached {dest.name} ({got / (1024 * 1024):.1f} MiB)")
            return
        dest.unlink()

    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_suffix(dest.suffix + ".part")
    url = await client.resolve_public_url(openlist_path)
    timeout = httpx.Timeout(connect=60.0, read=600.0, write=120.0, pool=60.0)
    last_report = time.time()

    for attempt in range(1, 6):
        offset = part.stat().st_size if part.is_file() else 0
        if want > 0 and offset >= want:
            break
        headers = {"User-Agent": "pan.baidu.com"}
        if offset > 0:
            headers["Range"] = f"bytes={offset}-"
            _log(f"resume {dest.name} from {offset / (1024 * 1024):.1f} MiB (try {attempt})")
        else:
            _log(f"download {dest.name} … (try {attempt})")
        try:
            async with httpx.AsyncClient(
                follow_redirects=True, timeout=timeout, headers=headers
            ) as http:
                async with http.stream("GET", url) as resp:
                    if resp.status_code >= 400:
                        raise RuntimeError(f"download HTTP {resp.status_code}")
                    mode = "ab" if offset > 0 else "wb"
                    with part.open(mode) as fh:
                        async for chunk in resp.aiter_bytes(1024 * 1024):
                            fh.write(chunk)
                            offset += len(chunk)
                            now = time.time()
                            if now - last_report >= 25:
                                _log(f"  … {offset / (1024 * 1024):.1f} MiB")
                                last_report = now
        except httpx.HTTPError as exc:
            _log(f"download error: {exc}")
            if attempt >= 5:
                raise RuntimeError(f"download failed after retries: {exc}") from exc
            await asyncio.sleep(min(30, attempt * 5))
            continue
        if want <= 0 or offset >= want:
            break

    if want > 0 and part.stat().st_size != want:
        raise RuntimeError(
            f"download size mismatch {part.stat().st_size} != {want} for {dest.name}"
        )
    part.replace(dest)
    _log(f"download done {dest.name} ({dest.stat().st_size / (1024 * 1024):.1f} MiB)")


def _ffmpeg_clip(
    source_path: Path,
    dest: Path,
    *,
    start_ms: int,
    end_ms: int,
) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    start_s = start_ms / 1000.0
    duration_s = max(1.0, (end_ms - start_ms) / 1000.0)
    cmd = [
        "ffmpeg",
        "-hide_banner",
        "-loglevel",
        "error",
        "-y",
        "-ss",
        f"{start_s:.3f}",
        "-i",
        str(source_path),
        "-t",
        f"{duration_s:.3f}",
        "-map",
        "0:v:0?",
        "-map",
        "0:a:0?",
        "-c:v",
        "libx264",
        "-preset",
        "veryfast",
        "-crf",
        "23",
        "-c:a",
        "aac",
        "-b:a",
        "128k",
        "-movflags",
        "+faststart",
        str(dest),
    ]
    _log(f"ffmpeg clip → {dest.name} ({duration_s:.0f}s)")
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip() or f"ffmpeg exit {proc.returncode}")
    if not dest.is_file() or dest.stat().st_size < 10_000:
        raise RuntimeError(f"clip output too small: {dest}")


def _should_skip_upload(rel: str, local: Path, *, skip_existing: bool) -> bool:
    if not skip_existing:
        return False
    remote = oss_storage.object_content_length(rel)
    if remote is None or remote <= 0:
        return False
    local_size = local.stat().st_size
    return remote == local_size or remote > 0


async def _ingest_clip(
    row: dict,
    *,
    client: OpenListClient,
    skip_existing: bool,
    work_dir: Path,
    dry_run: bool,
    series_slug: str,
    openlist_base: str | None,
    allow_missing_subs: bool,
) -> str:
    clip_id = str(row["clip_id"])
    label = str(row["source_episode_label"])
    start_ms = int(row["start_ms"])
    end_ms = int(row["end_ms"])
    video_rel = str(row["video_rel"])
    en_rel = str(row.get("subtitle_en_rel") or "")
    zh_rel = str(row.get("subtitle_zh_rel") or "")
    slug = str(row.get("series_slug") or series_slug).strip().lower()

    # Per-clip absolute OpenList overrides win over series layout.
    override_video = str(row.get("openlist_video") or "").strip()
    override_en = str(row.get("openlist_en") or "").strip()
    override_zh = str(row.get("openlist_zh") or "").strip()
    if override_video:
        video_path, en_path, zh_path = (
            override_video,
            override_en or None,
            override_zh or None,
        )
    else:
        video_path, en_path, zh_path = _episode_openlist_paths(
            label,
            series_slug=slug,
            openlist_base=openlist_base,
        )
        if override_en:
            en_path = override_en
        if override_zh:
            zh_path = override_zh

    clip_dir = work_dir / clip_id
    local_video = clip_dir / "video.mp4"
    local_en = clip_dir / "en.srt"
    local_zh = clip_dir / "zh.srt"

    clip_dir.mkdir(parents=True, exist_ok=True)

    video_skip = skip_existing and oss_storage.object_exists(video_rel)
    en_skip = (not en_rel) or (skip_existing and oss_storage.object_exists(en_rel))
    zh_skip = (not zh_rel) or (skip_existing and oss_storage.object_exists(zh_rel))
    if video_skip and en_skip and zh_skip:
        _log(f"[{clip_id}] skip (OSS exists)")
        return "skip"

    if dry_run:
        _log(
            f"[{clip_id}] dry-run {slug} {label} {start_ms}-{end_ms} "
            f"video={video_path} en={en_path or '-'} zh={zh_path or '-'}"
        )
        return "dry"

    has_en = False
    has_zh = False
    if en_path and en_rel:
        try:
            en_bytes = await client.download_bytes(en_path, max_bytes=4 * 1024 * 1024)
            en_cues = _parse_srt_cues(en_bytes.decode("utf-8", errors="replace"))
            local_en.write_text(slice_srt(en_cues, start_ms, end_ms), encoding="utf-8")
            has_en = True
        except (OpenListError, OSError, RuntimeError, ValueError) as exc:
            if not allow_missing_subs:
                raise
            _log(f"[{clip_id}] EN softsub missing ({exc}); continuing video-only")
    elif en_rel and not allow_missing_subs:
        raise RuntimeError(f"[{clip_id}] no OpenList EN path configured")

    if zh_path and zh_rel:
        try:
            zh_bytes = await client.download_bytes(zh_path, max_bytes=6 * 1024 * 1024)
            zh_cues = _parse_srt_cues(zh_bytes.decode("utf-8", errors="replace"))
            local_zh.write_text(slice_srt(zh_cues, start_ms, end_ms), encoding="utf-8")
            has_zh = True
        except (OpenListError, OSError, RuntimeError, ValueError) as exc:
            if not allow_missing_subs:
                raise
            _log(f"[{clip_id}] ZH softsub missing ({exc}); continuing")

    source_name = f"{slug}-{label}.mkv"
    source_mkv = work_dir / "sources" / source_name
    await _download_mkv(client, video_path, source_mkv)
    _ffmpeg_clip(source_mkv, local_video, start_ms=start_ms, end_ms=end_ms)

    if not _should_skip_upload(video_rel, local_video, skip_existing=skip_existing):
        oss_storage.put_file(video_rel, local_video, content_type="video/mp4")
        _log(f"[{clip_id}] uploaded {video_rel}")
    else:
        _log(f"[{clip_id}] video exists on OSS")

    if has_en and en_rel:
        if not _should_skip_upload(en_rel, local_en, skip_existing=skip_existing):
            oss_storage.put_file(en_rel, local_en, content_type="application/x-subrip")
    if has_zh and zh_rel and local_zh.is_file():
        if not _should_skip_upload(zh_rel, local_zh, skip_existing=skip_existing):
            oss_storage.put_file(zh_rel, local_zh, content_type="application/x-subrip")

    for path in (local_video, local_en, local_zh):
        if path.is_file():
            path.unlink(missing_ok=True)
    try:
        clip_dir.rmdir()
    except OSError:
        pass
    return "ok"


async def _main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--series", default="desperate-housewives")
    parser.add_argument("--skip-existing", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument(
        "--openlist-base",
        default="",
        help="Override OpenList season folder for this series",
    )
    parser.add_argument(
        "--allow-missing-subs",
        action="store_true",
        help="Cut/upload video even when EN/ZH sidecar SRT is absent (Friends)",
    )
    parser.add_argument(
        "--work-dir",
        type=Path,
        default=Path("/var/tmp/ae-drama-hl"),
    )
    args = parser.parse_args()

    if not args.dry_run and not oss_storage.oss_configured():
        _log("OSS not configured")
        return 1

    raw = json.loads(catalog_path().read_text(encoding="utf-8"))
    clips = raw.get("clips") if isinstance(raw.get("clips"), list) else []
    want = args.series.strip().lower()
    bases = raw.get("openlist_bases") if isinstance(raw.get("openlist_bases"), dict) else {}
    catalog_base = str(bases.get(want) or "").strip() or None
    openlist_base = args.openlist_base.strip() or catalog_base
    selected = [
        c
        for c in clips
        if isinstance(c, dict)
        and str(c.get("series_slug") or raw.get("series_slug") or "").lower() == want
    ]
    if not selected:
        _log(f"no clips for series {want}")
        return 1

    # Friends layout has no sidecar SRT — default allow-missing when series needs whisperx.
    allow_missing = args.allow_missing_subs or want == "friends"

    client = OpenListClient()
    args.work_dir.mkdir(parents=True, exist_ok=True)
    stats = {"ok": 0, "skip": 0, "fail": 0, "dry": 0}
    for row in selected:
        try:
            status = await _ingest_clip(
                row,
                client=client,
                skip_existing=args.skip_existing,
                work_dir=args.work_dir,
                dry_run=args.dry_run,
                series_slug=want,
                openlist_base=openlist_base,
                allow_missing_subs=allow_missing,
            )
            stats[status if status in stats else "ok"] += 1
        except (OpenListError, OSError, RuntimeError, ValueError) as exc:
            stats["fail"] += 1
            _log(f"[{row.get('clip_id')}] FAIL: {exc}")

    _log(f"done {stats}")
    return 0 if stats["fail"] == 0 else 2


if __name__ == "__main__":
    raise SystemExit(asyncio.run(_main()))