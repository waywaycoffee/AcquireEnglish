#!/usr/bin/env python3
"""Scan YouTube channels for downloadable English .srt (no Shorts).

Writes:
  tools/word_clips/tmp/yt_en_srt_whitelist.json
  tools/word_clips/tmp/yt_en_srt_scan_report.md
  tools/word_clips/tmp/yt_en_srt_scan_results.json

Does NOT download full videos. Does NOT ASR.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path

_TOOLS = Path(__file__).resolve().parent
_DEFAULT_YTDLP = _TOOLS / ".venv" / "bin" / "yt-dlp"
_DEFAULT_OUT = _TOOLS / "tmp"
_DEFAULT_WORK = Path("/tmp/yt_full_scan")

# Main channels only — explicitly exclude Shorts lesson channel /shorts tab.
CHANNELS: dict[str, str] = {
    "bob": "https://www.youtube.com/@LearnEnglishwithBobtheCanadian/videos",
    "volka": "https://www.youtube.com/@VolkaEnglish/videos",
}

_EN_MANUAL = re.compile(r"^en(-[A-Za-z]+)?$", re.I)
_EN_ANY = re.compile(r"^en(-[A-Za-z0-9]+)?$", re.I)


def _env_with_proxy(proxy: str | None) -> dict[str, str]:
    env = os.environ.copy()
    if proxy:
        for k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY"):
            env[k] = proxy
    return env


def _run(
    ytdlp: Path,
    args: list[str],
    *,
    proxy: str | None,
    timeout: int,
) -> subprocess.CompletedProcess[str]:
    cmd = [str(ytdlp)]
    if proxy:
        cmd += ["--proxy", proxy]
    cmd += args
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
        env=_env_with_proxy(proxy),
    )


def list_channel_ids(
    ytdlp: Path,
    *,
    channel: str,
    url: str,
    work: Path,
    proxy: str | None,
    timeout: int,
) -> list[dict]:
    """Return [{id,title,duration}] excluding YouTube Shorts."""
    out_path = work / "ids" / f"{channel}.jsonl"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    # duration for Shorts filter; flat playlist is faster but duration often NA —
    # use --print with tab fields; yt-dlp still walks the tab.
    p = _run(
        ytdlp,
        [
            "--flat-playlist",
            "--print",
            "%(id)s\t%(title)s\t%(duration)s\t%(webpage_url)s",
            url,
        ],
        proxy=proxy,
        timeout=timeout,
    )
    (work / "logs" / f"{channel}_list.err").write_text(
        (p.stdout or "") + "\n---\n" + (p.stderr or ""), encoding="utf-8"
    )
    rows: list[dict] = []
    seen: set[str] = set()
    for line in (p.stdout or "").splitlines():
        # yt-dlp may print a literal "\t" sequence instead of a real tab.
        if "\\t" in line and "\t" not in line:
            parts = line.split("\\t")
        else:
            parts = line.split("\t")
        if len(parts) < 2:
            continue
        vid = parts[0].strip()
        if not vid or vid in seen or vid == "NA":
            continue
        title = parts[1].strip() if len(parts) > 1 else ""
        dur_raw = parts[2].strip() if len(parts) > 2 else "NA"
        page = parts[3].strip() if len(parts) > 3 else f"https://www.youtube.com/watch?v={vid}"
        # Drop Shorts: /shorts/ URL, duration < 60, or #Shorts title marker.
        if "/shorts/" in page.lower():
            continue
        tl = title.lower()
        if " #shorts" in tl or title.strip().endswith("#Shorts"):
            continue
        duration: float | None = None
        if dur_raw not in ("", "NA", "None", "null"):
            try:
                duration = float(dur_raw)
            except ValueError:
                duration = None
        if duration is not None and duration > 0 and duration < 60:
            continue
        seen.add(vid)
        rows.append(
            {
                "channel": channel,
                "id": vid,
                "title": title,
                "duration": duration,
                "url": f"https://www.youtube.com/watch?v={vid}",
            }
        )
    with out_path.open("w", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")
    return rows


def parse_list_subs(text: str) -> tuple[set[str], set[str]]:
    manual: set[str] = set()
    auto: set[str] = set()
    section: str | None = None
    for line in text.splitlines():
        if "Available automatic captions" in line:
            section = "auto"
            continue
        if "Available subtitles" in line:
            section = "manual"
            continue
        if section == "manual" and "has no subtitles" in line:
            continue
        m = re.match(r"^([A-Za-z0-9\-]+)\s+", line)
        if not m or section is None:
            continue
        lang = m.group(1)
        if lang.lower() in {"language", "name", "formats", "id"}:
            continue
        (manual if section == "manual" else auto).add(lang)
    return manual, auto


def probe_one(
    ytdlp: Path,
    row: dict,
    *,
    work: Path,
    proxy: str | None,
    timeout: int,
    write_srt: bool,
) -> dict:
    ch = row["channel"]
    vid = row["id"]
    subdir = work / "subs" / ch / vid
    subdir.mkdir(parents=True, exist_ok=True)
    list_path = subdir / "list_subs.txt"

    out = dict(row)
    out.update(
        {
            "class": "unknown",
            "kind": None,
            "manual_langs": [],
            "auto_langs_en_zh": [],
            "en_manual": False,
            "en_auto": False,
            "zh_manual": False,
            "zh_auto": False,
            "wrote_srt": [],
            "error": None,
        }
    )

    try:
        p = _run(
            ytdlp,
            [
                "--skip-download",
                "--list-subs",
                "--no-playlist",
                "--impersonate",
                "chrome",
                row["url"],
            ],
            proxy=proxy,
            timeout=timeout,
        )
        text = (p.stdout or "") + "\n" + (p.stderr or "")
        list_path.write_text(text, encoding="utf-8")
    except subprocess.TimeoutExpired:
        out["class"] = "timeout_list"
        out["error"] = f"list-subs timeout {timeout}s"
        return out
    except Exception as exc:  # noqa: BLE001
        out["class"] = "error"
        out["error"] = str(exc)
        return out

    manual, auto = parse_list_subs(text)
    out["manual_langs"] = sorted(manual)
    out["auto_langs_en_zh"] = sorted(
        a for a in auto if a.lower().startswith("en") or a.lower().startswith("zh")
    )
    out["en_manual"] = any(_EN_MANUAL.match(l) for l in manual)
    out["en_auto"] = any(_EN_ANY.match(l) or l.lower() in {"en", "en-orig"} for l in auto)
    out["zh_manual"] = any(l.lower().startswith("zh") for l in manual)
    out["zh_auto"] = any(l.lower().startswith("zh") for l in auto)

    wrote: list[str] = []
    if write_srt and (out["en_manual"] or out["en_auto"]):
        sub_langs = "en,en-US,en-GB" if out["en_manual"] else "en,en-US"
        cmd = [
            "--skip-download",
            "--write-subs",
            "--sub-langs",
            sub_langs,
            "--convert-subs",
            "srt",
            "--no-playlist",
            "--impersonate",
            "chrome",
            "-o",
            str(subdir / f"{vid}.%(ext)s"),
            row["url"],
        ]
        if not out["en_manual"] and out["en_auto"]:
            cmd.insert(cmd.index("--write-subs") + 1, "--write-auto-subs")
        try:
            p2 = _run(ytdlp, cmd, proxy=proxy, timeout=timeout)
            (subdir / "write.log").write_text(
                (p2.stdout or "") + "\n" + (p2.stderr or ""), encoding="utf-8"
            )
            wrote = sorted(p.name for p in subdir.glob("*.srt") if p.stat().st_size > 40)
        except subprocess.TimeoutExpired:
            out["error"] = f"write-subs timeout {timeout}s"
        except Exception as exc:  # noqa: BLE001
            out["error"] = str(exc)

    out["wrote_srt"] = wrote
    if out["en_manual"] and wrote:
        out["class"] = "manual_EN"
        out["kind"] = "manual"
    elif out["en_manual"]:
        out["class"] = "manual_EN_listed_but_write_failed"
        out["kind"] = "manual"
    elif out["en_auto"] and wrote:
        out["class"] = "auto_EN_only"
        out["kind"] = "auto"
    elif out["en_auto"]:
        out["class"] = "auto_EN_listed_but_write_failed"
        out["kind"] = "auto"
    else:
        out["class"] = "no_EN"
    return out


def build_report(results: list[dict], out_dir: Path) -> tuple[Path, Path]:
    lines: list[str] = []
    lines.append("# YouTube EN SRT full-channel scan — Bob / Volka (no Shorts)")
    lines.append("")
    lines.append("Shorts excluded: Bob short-lessons channel not scanned; `/shorts/` URLs and duration < 60s dropped.")
    lines.append("No full videos downloaded in this scan step; no ASR.")
    lines.append("")

    for ch, label in [
        ("bob", "Bob main (@LearnEnglishwithBobtheCanadian/videos)"),
        ("volka", "Volka English (@VolkaEnglish/videos)"),
    ]:
        rs = [r for r in results if r["channel"] == ch]
        c = Counter(r["class"] for r in rs)
        lines.append(f"## {label}")
        lines.append(f"Listed (after Shorts filter): {len(rs)}")
        lines.append(f"- manual_EN (listed+wrote .srt): {c.get('manual_EN', 0)}")
        lines.append(f"- auto_EN_only (listed+wrote .srt): {c.get('auto_EN_only', 0)}")
        lines.append(
            f"- listed but write failed: "
            f"{c.get('manual_EN_listed_but_write_failed', 0) + c.get('auto_EN_listed_but_write_failed', 0)}"
        )
        lines.append(f"- no_EN: {c.get('no_EN', 0)}")
        lines.append(f"- timeout/error: {c.get('timeout_list', 0) + c.get('error', 0)}")
        lines.append("")

    wl = [
        r
        for r in results
        if r["class"] in {"manual_EN", "auto_EN_only"} and r.get("wrote_srt")
    ]
    lines.append("## Whitelist (confirmed downloadable English .srt)")
    lines.append(f"Total: {len(wl)} "
                 f"(manual={sum(1 for r in wl if r['class']=='manual_EN')}, "
                 f"auto={sum(1 for r in wl if r['class']=='auto_EN_only')})")
    lines.append("")

    report_path = out_dir / "yt_en_srt_scan_report.md"
    report_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    wl_out = []
    for r in wl:
        wl_out.append(
            {
                "channel": r["channel"],
                "id": r["id"],
                "title": r.get("title"),
                "url": r.get("url") or f"https://www.youtube.com/watch?v={r['id']}",
                "kind": "manual" if r["class"] == "manual_EN" else "auto",
                "duration": r.get("duration"),
                "srt_files": r.get("wrote_srt"),
                "zh_manual": r.get("zh_manual"),
                "zh_auto": r.get("zh_auto"),
            }
        )
    wl_path = out_dir / "yt_en_srt_whitelist.json"
    wl_path.write_text(json.dumps(wl_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return report_path, wl_path


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--ytdlp", type=Path, default=_DEFAULT_YTDLP)
    ap.add_argument("--out", type=Path, default=_DEFAULT_OUT)
    ap.add_argument("--work", type=Path, default=_DEFAULT_WORK)
    ap.add_argument("--proxy", default=os.environ.get("https_proxy") or os.environ.get("HTTPS_PROXY") or "")
    ap.add_argument("--channels", default="bob,volka")
    ap.add_argument("--list-timeout", type=int, default=600)
    ap.add_argument("--probe-timeout", type=int, default=90)
    ap.add_argument("--sleep", type=float, default=0.8)
    ap.add_argument("--no-write-srt", action="store_true", help="Only list-subs classify")
    ap.add_argument("--resume", action="store_true", help="Skip ids already in results.json")
    ap.add_argument("--limit", type=int, default=0, help="Per-channel probe cap (0=all)")
    args = ap.parse_args(argv)

    if not args.ytdlp.is_file():
        print(f"yt-dlp missing: {args.ytdlp}", file=sys.stderr)
        return 2

    args.out.mkdir(parents=True, exist_ok=True)
    args.work.mkdir(parents=True, exist_ok=True)
    (args.work / "logs").mkdir(parents=True, exist_ok=True)
    proxy = args.proxy or None
    wanted = {c.strip() for c in args.channels.split(",") if c.strip()}

    all_rows: list[dict] = []
    for ch, url in CHANNELS.items():
        if ch not in wanted:
            continue
        print(f"listing {ch} …", flush=True)
        rows = list_channel_ids(
            args.ytdlp,
            channel=ch,
            url=url,
            work=args.work,
            proxy=proxy,
            timeout=args.list_timeout,
        )
        print(f"  {ch}: {len(rows)} videos after Shorts filter", flush=True)
        all_rows.extend(rows)

    results_path = args.out / "yt_en_srt_scan_results.json"
    results: list[dict] = []
    done_ids: set[tuple[str, str]] = set()
    if args.resume and results_path.is_file():
        try:
            prev = json.loads(results_path.read_text(encoding="utf-8"))
            if isinstance(prev, list):
                results = [r for r in prev if isinstance(r, dict) and r.get("id")]
                done_ids = {(str(r.get("channel")), str(r["id"])) for r in results}
                print(f"resume: {len(done_ids)} already probed", flush=True)
        except json.JSONDecodeError:
            pass

    # Probe per channel with optional limit
    by_ch: dict[str, list[dict]] = {}
    for r in all_rows:
        by_ch.setdefault(r["channel"], []).append(r)

    write_srt = not args.no_write_srt
    for ch, rows in by_ch.items():
        if args.limit > 0:
            rows = rows[: args.limit]
        for i, row in enumerate(rows, 1):
            key = (row["channel"], row["id"])
            if key in done_ids:
                continue
            print(f"[{ch} {i}/{len(rows)}] probe {row['id']} …", flush=True)
            if i > 1:
                time.sleep(max(0.0, args.sleep))
            probed = probe_one(
                args.ytdlp,
                row,
                work=args.work,
                proxy=proxy,
                timeout=args.probe_timeout,
                write_srt=write_srt,
            )
            results.append(probed)
            done_ids.add(key)
            # checkpoint
            results_path.write_text(
                json.dumps(results, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
            print(f"  → {probed['class']}", flush=True)

    report, wl = build_report(results, args.out)
    print(f"report={report}")
    print(f"whitelist={wl}")
    c = Counter(r["class"] for r in results)
    print("classes", dict(c))
    print("whitelist_n", sum(1 for r in results if r["class"] in {"manual_EN", "auto_EN_only"} and r.get("wrote_srt")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
