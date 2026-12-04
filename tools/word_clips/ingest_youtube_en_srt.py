#!/usr/bin/env python3
"""Download YouTube video + English .srt for Bob/Volka word-clip corpus.

Bounded first-batch ingest. Does NOT run ASR. Chinese .srt is downloaded
only when YouTube already exposes a zh track (manual preferred).

Layout (local cache):
  {cache}/samples/{bob|volka}/{video_id}.mp4
  {cache}/samples/{bob|volka}/{video_id}.en.srt
  {cache}/samples/{bob|volka}/{video_id}.zh.srt   # optional

OSS relative paths (after upload):
  misc/word_clips/samples/{bob|volka}/{video_id}.mp4
  misc/word_clips/samples/{bob|volka}/{video_id}.en.srt

Requires: tools/word_clips/.venv yt-dlp (+ curl_cffi recommended), and a
YouTube-reachable proxy when direct access is blocked.

Example:
  tools/word_clips/.venv/bin/python tools/word_clips/ingest_youtube_en_srt.py \\
    --whitelist tools/word_clips/tmp/yt_en_srt_whitelist.json \\
    --channels bob,volka --per-channel 12 --manual-only \\
    --proxy http://127.0.0.1:7890
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

_TOOLS = Path(__file__).resolve().parent
_DEFAULT_YTDLP = _TOOLS / ".venv" / "bin" / "yt-dlp"
_DEFAULT_CACHE = _TOOLS / "cache"
_DEFAULT_WHITELIST = _TOOLS / "tmp" / "yt_en_srt_whitelist.json"

# Prefer H.264 MP4 ≤720p to keep first-batch sizes sane.
_FORMAT = (
    "bv*[height<=720][ext=mp4]+ba[ext=m4a]/"
    "b[height<=720][ext=mp4]/"
    "bv*[height<=720]+ba/"
    "b[height<=720]/b"
)


def _load_whitelist(path: Path) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, list):
        raise SystemExit(f"whitelist must be a JSON list: {path}")
    return [row for row in data if isinstance(row, dict) and row.get("id")]


def _pick_batch(
    rows: list[dict],
    *,
    channels: set[str],
    per_channel: int,
    manual_only: bool,
) -> list[dict]:
    out: list[dict] = []
    counts: dict[str, int] = {c: 0 for c in channels}
    for row in rows:
        ch = str(row.get("channel") or "")
        if ch not in channels:
            continue
        if manual_only and str(row.get("kind") or "") != "manual":
            continue
        if counts[ch] >= per_channel:
            continue
        out.append(row)
        counts[ch] += 1
    return out


def _already_done(outdir: Path, vid: str) -> bool:
    mp4 = outdir / f"{vid}.mp4"
    en = outdir / f"{vid}.en.srt"
    return mp4.is_file() and mp4.stat().st_size > 50_000 and en.is_file() and en.stat().st_size > 40


def _normalize_subs(outdir: Path, vid: str) -> Path | None:
    """Pick best EN srt and rename to {vid}.en.srt; optional zh → {vid}.zh.srt."""
    en_candidates = [
        outdir / f"{vid}.en.srt",
        outdir / f"{vid}.en-US.srt",
        outdir / f"{vid}.en-GB.srt",
    ]
    # yt-dlp may leave other en*.srt names
    en_candidates.extend(sorted(outdir.glob(f"{vid}.en*.srt")))
    en_path: Path | None = None
    for cand in en_candidates:
        if cand.is_file() and cand.stat().st_size > 40:
            # Prefer exact .en.srt / .en-US.srt over auto-translated en-en*
            name = cand.name.lower()
            if "en-en" in name or "en-orig" in name:
                continue
            en_path = cand
            break
    if en_path is None:
        for cand in en_candidates:
            if cand.is_file() and cand.stat().st_size > 40:
                en_path = cand
                break
    if en_path is None:
        return None
    target = outdir / f"{vid}.en.srt"
    if en_path.resolve() != target.resolve():
        target.write_bytes(en_path.read_bytes())

    zh_cands = [
        outdir / f"{vid}.zh.srt",
        outdir / f"{vid}.zh-Hans.srt",
        outdir / f"{vid}.zh-CN.srt",
        outdir / f"{vid}.zh-Hant.srt",
    ]
    zh_cands.extend(sorted(outdir.glob(f"{vid}.zh*.srt")))
    for cand in zh_cands:
        if cand.is_file() and cand.stat().st_size > 40:
            # Skip auto-translated zh-*-en* if a simpler name exists later; take first.
            zh_target = outdir / f"{vid}.zh.srt"
            if cand.resolve() != zh_target.resolve():
                zh_target.write_bytes(cand.read_bytes())
            break
    return target if target.is_file() else None


def _run_yt(
    ytdlp: Path,
    *,
    url: str,
    outtmpl: str,
    proxy: str | None,
    sub_langs: str,
    write_auto: bool,
    timeout: int,
    cookies: Path | None = None,
) -> subprocess.CompletedProcess[str]:
    cmd = [
        str(ytdlp),
        "--no-playlist",
        "--impersonate",
        "chrome",
        "-f",
        _FORMAT,
        "--merge-output-format",
        "mp4",
        "--write-subs",
        "--sub-langs",
        sub_langs,
        "--convert-subs",
        "srt",
        "--retries",
        "3",
        "--fragment-retries",
        "3",
        "-o",
        outtmpl,
        url,
    ]
    if write_auto:
        cmd.insert(cmd.index("--write-subs") + 1, "--write-auto-subs")
    if proxy:
        cmd[1:1] = ["--proxy", proxy]
    if cookies and cookies.is_file():
        cmd[1:1] = ["--cookies", str(cookies)]
    env = os.environ.copy()
    if proxy:
        env.setdefault("https_proxy", proxy)
        env.setdefault("http_proxy", proxy)
        env.setdefault("HTTPS_PROXY", proxy)
        env.setdefault("HTTP_PROXY", proxy)
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
        env=env,
    )


def ingest_one(
    row: dict,
    *,
    ytdlp: Path,
    cache: Path,
    proxy: str | None,
    sleep_s: float,
    timeout: int,
    cookies: Path | None = None,
) -> dict:
    ch = str(row["channel"])
    # Map bob_short → bob for OSS folder (optional short channel still under bob/)
    folder = "bob" if ch.startswith("bob") else ch
    vid = str(row["id"])
    title = str(row.get("title") or vid)
    kind = str(row.get("kind") or "manual")
    outdir = cache / "samples" / folder
    outdir.mkdir(parents=True, exist_ok=True)
    result = {
        "channel": folder,
        "source_channel": ch,
        "id": vid,
        "title": title,
        "kind": kind,
        "status": "unknown",
        "mp4": None,
        "en_srt": None,
        "zh_srt": None,
        "error": None,
    }
    if _already_done(outdir, vid):
        result["status"] = "skip_existing"
        result["mp4"] = str(outdir / f"{vid}.mp4")
        result["en_srt"] = str(outdir / f"{vid}.en.srt")
        zh = outdir / f"{vid}.zh.srt"
        if zh.is_file():
            result["zh_srt"] = str(zh)
        return result

    url = str(row.get("url") or f"https://www.youtube.com/watch?v={vid}")
    outtmpl = str(outdir / f"{vid}.%(ext)s")

    # Manual: prefer en / en-US only (avoid 429 from many auto langs).
    # Auto-only rows: allow write-auto-subs for en.
    if kind == "manual":
        sub_langs = "en,en-US,en-GB"
        write_auto = False
    else:
        sub_langs = "en,en-US"
        write_auto = True

    # Also pull Chinese only if already present (manual zh rare; do not ASR).
    # Keep zh out of first pass to reduce 429; second lightweight pass optional.
    time.sleep(max(0.0, sleep_s))
    try:
        p = _run_yt(
            ytdlp,
            url=url,
            outtmpl=outtmpl,
            proxy=proxy,
            sub_langs=sub_langs,
            write_auto=write_auto,
            timeout=timeout,
            cookies=cookies,
        )
        log = outdir / f"{vid}.yt-dlp.log"
        log.write_text((p.stdout or "") + "\n" + (p.stderr or ""), encoding="utf-8")
    except subprocess.TimeoutExpired:
        result["status"] = "timeout"
        result["error"] = f"yt-dlp timeout after {timeout}s"
        return result
    except Exception as exc:  # noqa: BLE001
        result["status"] = "error"
        result["error"] = str(exc)
        return result

    mp4 = outdir / f"{vid}.mp4"
    # Some merges land as .mkv briefly; rename if needed
    if not mp4.is_file():
        for alt in outdir.glob(f"{vid}.*"):
            if alt.suffix.lower() in {".mp4", ".mkv", ".webm", ".m4v"} and alt.stat().st_size > 50_000:
                if alt.suffix.lower() != ".mp4":
                    # keep original; index_oss_samples accepts mp4/mkv/webm
                    mp4 = alt
                else:
                    mp4 = alt
                break

    en = _normalize_subs(outdir, vid)
    if not mp4.is_file() or mp4.stat().st_size < 50_000:
        result["status"] = "missing_video"
        result["error"] = (p.stderr or "")[-400:] if p.returncode else "mp4 missing"
        return result
    if en is None:
        result["status"] = "missing_en_srt"
        result["mp4"] = str(mp4)
        result["error"] = "English .srt not written"
        return result

    result["status"] = "ok"
    result["mp4"] = str(mp4)
    result["en_srt"] = str(en)
    zh = outdir / f"{vid}.zh.srt"
    if zh.is_file():
        result["zh_srt"] = str(zh)
    return result


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--whitelist", type=Path, default=_DEFAULT_WHITELIST)
    ap.add_argument("--channels", default="bob,volka", help="Comma list: bob,volka,bob_short")
    ap.add_argument("--per-channel", type=int, default=12)
    ap.add_argument("--manual-only", action="store_true", default=True)
    ap.add_argument("--include-auto", action="store_true", help="Also take auto-EN whitelist rows")
    ap.add_argument("--cache", type=Path, default=_DEFAULT_CACHE)
    ap.add_argument("--ytdlp", type=Path, default=_DEFAULT_YTDLP)
    ap.add_argument("--proxy", default=os.environ.get("https_proxy") or os.environ.get("HTTPS_PROXY") or "")
    ap.add_argument(
        "--cookies",
        type=Path,
        default=None,
        help="Netscape cookies.txt for YouTube bot checks (e.g. /tmp/yt_full_scan/youtube.cookies.txt)",
    )
    ap.add_argument("--sleep", type=float, default=1.5, help="Pause between videos")
    ap.add_argument("--timeout", type=int, default=600, help="Per-video yt-dlp timeout seconds")
    ap.add_argument("--manifest", type=Path, default=None, help="Write JSONL ingest results")
    args = ap.parse_args(argv)

    if args.include_auto:
        args.manual_only = False
    if not args.ytdlp.is_file():
        print(f"yt-dlp not found: {args.ytdlp}", file=sys.stderr)
        return 2
    if not args.whitelist.is_file():
        print(f"whitelist missing: {args.whitelist}", file=sys.stderr)
        return 2

    channels = {c.strip() for c in args.channels.split(",") if c.strip()}
    # Always include bob_short under bob channel quota only if requested explicitly
    rows = _load_whitelist(args.whitelist)
    batch = _pick_batch(
        rows,
        channels=channels,
        per_channel=args.per_channel,
        manual_only=args.manual_only,
    )
    print(
        f"batch={len(batch)} channels={sorted(channels)} "
        f"manual_only={args.manual_only} proxy={args.proxy or '(none)'}",
        flush=True,
    )

    results: list[dict] = []
    for i, row in enumerate(batch, 1):
        print(f"[{i}/{len(batch)}] {row.get('channel')} {row.get('id')} …", flush=True)
        r = ingest_one(
            row,
            ytdlp=args.ytdlp,
            cache=args.cache,
            proxy=args.proxy or None,
            sleep_s=args.sleep if i > 1 else 0.0,
            timeout=args.timeout,
            cookies=args.cookies,
        )
        results.append(r)
        print(f"  → {r['status']} mp4={r.get('mp4')} en={r.get('en_srt')} err={r.get('error')}", flush=True)

    manifest = args.manifest or (args.cache / "ingest_manifest.jsonl")
    manifest.parent.mkdir(parents=True, exist_ok=True)
    with manifest.open("w", encoding="utf-8") as fh:
        for r in results:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")

    ok = sum(1 for r in results if r["status"] in {"ok", "skip_existing"})
    print(f"done ok_or_skip={ok}/{len(results)} manifest={manifest}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
