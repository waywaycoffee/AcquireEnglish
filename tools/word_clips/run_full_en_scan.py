#!/usr/bin/env python3
"""Resume-friendly full-channel EN list-subs scan (Bob/Volka, no Shorts)."""

from __future__ import annotations

import json
import os
import re
import subprocess
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

YT = Path(__file__).resolve().parent / ".venv" / "bin" / "yt-dlp"
PROXY = os.environ.get("https_proxy") or os.environ.get("HTTPS_PROXY") or "http://127.0.0.1:7890"
OUT = Path(__file__).resolve().parent / "tmp"
WORK = Path("/tmp/yt_full_scan")
COOKIES = WORK / "youtube.cookies.txt"
WORKERS = 3
TIMEOUT = 90

EN_MANUAL = re.compile(r"^en(-[A-Za-z]+)?$", re.I)
EN_ANY = re.compile(r"^en(-[A-Za-z0-9]+)?$", re.I)
DONE_CLASSES = {
    "manual_EN",
    "auto_EN_only",
    "members_only",
    "no_EN",
    "private_or_unavailable",
}


def load_rows() -> list[dict]:
    rows: list[dict] = []
    for ch in ("bob", "volka"):
        for line in (WORK / "ids" / f"{ch}.jsonl").read_text(encoding="utf-8").splitlines():
            if line.strip():
                rows.append(json.loads(line))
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


def probe(row: dict) -> dict:
    env = os.environ.copy()
    for k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY"):
        env[k] = PROXY
    cmd = [
        str(YT),
        "--proxy",
        PROXY,
        "--skip-download",
        "--list-subs",
        "--no-playlist",
        "--impersonate",
        "chrome",
        row["url"],
    ]
    if COOKIES.is_file():
        cmd[1:1] = ["--cookies", str(COOKIES)]
    else:
        # Fallback: Safari cookies on this Mac avoid YT bot interstitial.
        cmd[1:1] = ["--cookies-from-browser", os.environ.get("YTDLP_BROWSER") or "safari"]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=TIMEOUT, env=env)
        text = (p.stdout or "") + "\n" + (p.stderr or "")
    except subprocess.TimeoutExpired:
        return {**row, "class": "timeout_list", "kind": None, "error": "timeout"}
    except Exception as exc:  # noqa: BLE001
        return {**row, "class": "error", "kind": None, "error": str(exc)}

    subdir = WORK / "subs" / row["channel"] / row["id"]
    subdir.mkdir(parents=True, exist_ok=True)
    (subdir / "list_subs.txt").write_text(text, encoding="utf-8")

    low = text.lower()
    if "members-only" in low:
        return {**row, "class": "members_only", "kind": None, "error": "members_only"}
    if "sign in to confirm" in low or "not a bot" in low:
        return {**row, "class": "bot_blocked", "kind": None, "error": "bot_blocked"}
    if "private video" in low or "video unavailable" in low:
        return {**row, "class": "private_or_unavailable", "kind": None, "error": "unavailable"}

    manual, auto = parse_list_subs(text)
    en_manual = any(EN_MANUAL.match(l) for l in manual)
    en_auto = any(EN_ANY.match(l) or l.lower() in {"en", "en-orig"} for l in auto)
    if en_manual:
        cls, kind = "manual_EN", "manual"
    elif en_auto:
        cls, kind = "auto_EN_only", "auto"
    else:
        cls, kind = "no_EN", None
    return {
        **row,
        "class": cls,
        "kind": kind,
        "en_manual": en_manual,
        "en_auto": en_auto,
        "zh_manual": any(l.lower().startswith("zh") for l in manual),
        "zh_auto": any(l.lower().startswith("zh") for l in auto),
        "manual_langs": sorted(manual),
        "auto_langs_en_zh": sorted(
            a for a in auto if a.lower().startswith("en") or a.lower().startswith("zh")
        ),
        "wrote_srt": [],
        "error": None,
    }


def write_outputs(results: list[dict]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    results_path = OUT / "yt_en_srt_scan_results.json"
    results_path.write_text(json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    wl = []
    for r in results:
        if r.get("class") == "manual_EN":
            kind = "manual"
        elif r.get("class") == "auto_EN_only":
            kind = "auto"
        else:
            continue
        wl.append(
            {
                "channel": r["channel"],
                "id": r["id"],
                "title": r.get("title"),
                "url": r.get("url") or f"https://www.youtube.com/watch?v={r['id']}",
                "kind": kind,
                "duration": r.get("duration"),
                "srt_files": r.get("wrote_srt") or [],
                "zh_manual": r.get("zh_manual"),
                "zh_auto": r.get("zh_auto"),
                "confirmed_by": "list_subs",
            }
        )
    (OUT / "yt_en_srt_whitelist.json").write_text(
        json.dumps(wl, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    lines = [
        "# YouTube EN SRT full-channel scan — Bob / Volka (no Shorts)",
        "",
        "Shorts excluded (duration < 60s / #Shorts / short-lessons channel not scanned).",
        "Classification via `--list-subs` + browser cookies (no ASR).",
        "",
    ]
    for ch, label in (("bob", "Bob main"), ("volka", "Volka English")):
        rs = [r for r in results if r.get("channel") == ch]
        c = Counter(r.get("class") for r in rs)
        lines += [
            f"## {label}",
            f"Listed: {len(rs)}",
            f"- manual_EN: {c.get('manual_EN', 0)}",
            f"- auto_EN_only: {c.get('auto_EN_only', 0)}",
            f"- no_EN: {c.get('no_EN', 0)}",
            f"- members_only: {c.get('members_only', 0)}",
            f"- bot_blocked/timeout/error: "
            f"{c.get('bot_blocked', 0) + c.get('timeout_list', 0) + c.get('error', 0)}",
            f"- private_or_unavailable: {c.get('private_or_unavailable', 0)}",
            "",
        ]
    lines += [
        f"## Whitelist total: {len(wl)} "
        f"(manual={sum(1 for x in wl if x['kind'] == 'manual')}, "
        f"auto={sum(1 for x in wl if x['kind'] == 'auto')})",
        "",
    ]
    (OUT / "yt_en_srt_scan_report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(
        "checkpoint",
        dict(Counter(r.get("class") for r in results)),
        "whitelist",
        len(wl),
        flush=True,
    )


def main() -> int:
    rows = load_rows()
    results_path = OUT / "yt_en_srt_scan_results.json"
    done: dict[tuple[str, str], dict] = {}
    if results_path.is_file():
        prev = json.loads(results_path.read_text(encoding="utf-8"))
        for r in prev:
            if not isinstance(r, dict) or not r.get("id"):
                continue
            if r.get("class") in DONE_CLASSES:
                done[(str(r.get("channel")), str(r["id"]))] = r
            # retry bot_blocked / timeout / error

    todo = [r for r in rows if (r["channel"], r["id"]) not in done]
    print(
        f"total={len(rows)} done={len(done)} todo={len(todo)} "
        f"cookies={'yes' if COOKIES.is_file() else 'no'} workers={WORKERS}",
        flush=True,
    )
    results = list(done.values())
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        futs = {ex.submit(probe, r): r for r in todo}
        for i, fut in enumerate(as_completed(futs), 1):
            r = fut.result()
            results.append(r)
            if i % 10 == 0 or i == len(todo):
                uniq = {(x.get("channel"), x.get("id")): x for x in results}
                results = list(uniq.values())
                write_outputs(results)
                elapsed = time.time() - t0
                rate = i / max(elapsed, 1)
                eta = (len(todo) - i) / max(rate, 0.01)
                print(
                    f"progress {i}/{len(todo)} class={r.get('class')} "
                    f"rate={rate:.2f}/s eta_min={eta / 60:.1f}",
                    flush=True,
                )
            time.sleep(0.05)

    uniq = {(x.get("channel"), x.get("id")): x for x in results}
    results = sorted(
        uniq.values(),
        key=lambda r: (0 if r.get("channel") == "bob" else 1, r.get("id") or ""),
    )
    write_outputs(results)
    print("DONE", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
