#!/usr/bin/env python3
"""Curate Bob/Volka reco50 + corpus100 whitelists (reco ⊆ corpus).

Criteria (strict):
  - Bob 5–25 min, Volka 8–35 min
  - Drop sleep / 4h+ compilations / members-only / shorts
  - Prefer manual EN CC, Topic/Lesson, daily scenes, shadowing
  - Prefer already-downloaded cache/samples when eligible

Writes:
  tools/word_clips/tmp/yt_en_srt_whitelist_reco50.json
  tools/word_clips/tmp/yt_en_srt_whitelist_corpus100.json
  tools/word_clips/tmp/yt_en_srt_whitelist_curated50.json  (alias of reco50)

Example:
  python tools/word_clips/curate_bob_volka_sets.py
"""

from __future__ import annotations

import argparse
import json
import re
from collections import Counter
from pathlib import Path

_TOOLS = Path(__file__).resolve().parent
_TMP = _TOOLS / "tmp"
_CACHE = _TOOLS / "cache" / "samples"
_SCAN = _TMP / "yt_en_srt_scan_results.json"
_IDS = {
    "bob": Path("/tmp/yt_full_scan/ids/bob.jsonl"),
    "volka": Path("/tmp/yt_full_scan/ids/volka.jsonl"),
}

SLEEP = re.compile(
    r"sleep|hours of|overnight|10\+|7 hours|6 hours|4\+ hours|while you sleep",
    re.I,
)
MEMBERS = re.compile(r"members?\s*only|member\s*only", re.I)

TOPIC_PAT = [
    ("taxes", r"\btax"),
    ("grocery_food", r"grocery|food|restaurant|cook|eat|supermarket|market|candy|street food"),
    ("travel", r"travel|airport|hotel|flight|train|bus|trip|japan|canada|tokyo|mexico|china"),
    ("work", r"job|work|interview|office|career"),
    ("health", r"doctor|health|hospital|sick|medicine|injur"),
    ("money", r"money|bank|price|budget|pay|dollar"),
    ("home", r"home|house|apartment|rent|furniture|kitchen|chore|tour of my"),
    ("weather", r"weather|season|winter|summer|spring|halloween"),
    ("family", r"family|friend|relationship|date|wedding|tough times"),
    ("tech", r"electric|phone|computer|internet|tech|convenien"),
    ("grammar", r"grammar|tense|verb|noun|adjective|preposition|phrases? about|action verbs"),
    ("pronounce", r"pronounc|accent|shadow|sound fluent|listen and speak|speak with me|interjection"),
    ("welcome_intro", r"welcome|introduc|hello|get started|beginner|think in english"),
    ("daily", r"daily|routine|morning|day in|everyday|real daily"),
    ("vlog", r"vlog|walk|real life|real world|natural english|comprehensible|native english speakers"),
    ("lesson_topic", r"topic:|lesson only|let's learn english"),
]
PRIORITY = {name for name, _ in TOPIC_PAT}


def topic_of(title: str) -> str:
    t = (title or "").lower()
    for name, pat in TOPIC_PAT:
        if re.search(pat, t):
            return name
    return "other"


def load_ids() -> dict[str, dict]:
    out: dict[str, dict] = {}
    for ch, path in _IDS.items():
        if not path.is_file():
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            row = json.loads(line)
            out[str(row["id"])] = row
    return out


def load_local() -> set[tuple[str, str]]:
    ready: set[tuple[str, str]] = set()
    for ch in ("bob", "volka"):
        d = _CACHE / ch
        if not d.is_dir():
            continue
        for mp4 in d.glob("*.mp4"):
            if mp4.stat().st_size <= 50_000:
                continue
            if list(d.glob(f"{mp4.stem}.en*.srt")):
                ready.add((ch, mp4.stem))
    return ready


def duration_ok(channel: str, duration: float) -> bool:
    if duration <= 0:
        return False
    if channel == "bob":
        return 5 * 60 <= duration <= 25 * 60
    if channel == "volka":
        return 8 * 60 <= duration <= 35 * 60
    return False


def eligible(m: dict, *, require_manual: bool = True) -> bool:
    title = m.get("title") or ""
    if not title:
        return False
    if SLEEP.search(title) or MEMBERS.search(title):
        return False
    if m.get("class") in ("members_only", "short", "shorts"):
        return False
    if float(m.get("duration") or 0) >= 4 * 3600:
        return False
    if not duration_ok(str(m["channel"]), float(m.get("duration") or 0)):
        return False
    if require_manual and not (m.get("en_manual") or m.get("kind") == "manual"):
        return False
    return True


def score(m: dict, topic_counts: Counter, *, for_reco: bool) -> float:
    t = m["topic"]
    mins = float(m["duration"]) / 60.0
    target = 14 if m["channel"] == "bob" else 18
    s = 12.0 - abs(mins - target) * 0.35
    if m.get("local"):
        s += 10
    if m.get("en_manual") or m.get("kind") == "manual":
        s += 6
    if t in PRIORITY:
        s += 3
    if t == "other":
        s -= 3
    s -= topic_counts[t] * (4.0 if for_reco else 2.2)
    title_l = (m.get("title") or "").lower()
    if "topic:" in title_l or "lesson only" in title_l or "let's learn" in title_l:
        s += 2.5
    if re.search(r"shadow|pronounc|sound fluent|speak with me", title_l):
        s += 2
    if re.search(r"taxes|grocery|airport|travel|daily routine|introduce", title_l):
        s += 2
    return s


def build_pools(scan_rows: list[dict], ids: dict[str, dict], local: set[tuple[str, str]]) -> dict[str, dict[str, dict]]:
    pools: dict[str, dict[str, dict]] = {"bob": {}, "volka": {}}
    for r in scan_rows:
        ch = r.get("channel")
        if ch not in pools:
            continue
        vid = str(r["id"])
        title = str(r.get("title") or "")
        m = {
            "channel": ch,
            "id": vid,
            "title": title,
            "duration": float(r.get("duration") or 0),
            "url": r.get("url") or f"https://www.youtube.com/watch?v={vid}",
            "en_manual": bool(r.get("en_manual")),
            "kind": "manual" if r.get("en_manual") else (r.get("kind") or "auto"),
            "class": r.get("class") or "",
            "topic": topic_of(title),
            "local": (ch, vid) in local,
        }
        if eligible(m) or eligible(m, require_manual=False):
            pools[ch][vid] = m
    for ch, vid in local:
        if vid in pools[ch]:
            continue
        src = ids.get(vid) or {}
        title = str(src.get("title") or "")
        m = {
            "channel": ch,
            "id": vid,
            "title": title,
            "duration": float(src.get("duration") or 0),
            "url": src.get("url") or f"https://www.youtube.com/watch?v={vid}",
            "en_manual": True,
            "kind": "manual",
            "class": "",
            "topic": topic_of(title),
            "local": True,
        }
        if eligible(m) or eligible(m, require_manual=False):
            pools[ch][vid] = m
    return pools


def pick(
    pools: dict[str, dict[str, dict]],
    *,
    n_bob: int,
    n_volka: int,
    for_reco: bool,
    seed_ids: set[str],
) -> list[dict]:
    topic_counts: Counter = Counter()
    chosen: list[dict] = []
    for ch, n in (("bob", n_bob), ("volka", n_volka)):
        forced = []
        rest = []
        for m in pools[ch].values():
            if not eligible(m):
                continue
            (forced if m["id"] in seed_ids else rest).append(m)
        forced.sort(key=lambda m: -score(m, topic_counts, for_reco=for_reco))
        picked: list[dict] = []
        for m in forced:
            if len(picked) >= n:
                break
            picked.append(m)
            topic_counts[m["topic"]] += 1
        remaining = [m for m in rest if m["id"] not in {x["id"] for x in picked}]
        while len(picked) < n and remaining:
            best = max(remaining, key=lambda m: score(m, topic_counts, for_reco=for_reco))
            picked.append(best)
            topic_counts[best["topic"]] += 1
            remaining = [m for m in remaining if m["id"] != best["id"]]
        chosen.extend(picked)
    return chosen


def row_out(m: dict) -> dict:
    return {
        "channel": m["channel"],
        "id": m["id"],
        "title": m["title"],
        "url": m["url"],
        "kind": "manual" if m.get("en_manual") or m.get("kind") == "manual" else "auto",
        "duration": round(float(m["duration"]), 1),
        "topic": m["topic"],
        "local": bool(m.get("local")),
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--scan", type=Path, default=_SCAN)
    ap.add_argument("--reco-bob", type=int, default=30)
    ap.add_argument("--reco-volka", type=int, default=20)
    ap.add_argument("--corpus-bob", type=int, default=60)
    ap.add_argument("--corpus-volka", type=int, default=40)
    args = ap.parse_args(argv)

    if not args.scan.is_file():
        raise SystemExit(f"missing scan: {args.scan}")
    scan_rows = json.loads(args.scan.read_text(encoding="utf-8"))
    ids = load_ids()
    local = load_local()
    pools = build_pools(scan_rows, ids, local)
    local_eligible = {
        m["id"] for ch in pools for m in pools[ch].values() if m.get("local") and eligible(m)
    }
    reco = pick(
        pools,
        n_bob=args.reco_bob,
        n_volka=args.reco_volka,
        for_reco=True,
        seed_ids=local_eligible,
    )
    reco_ids = {m["id"] for m in reco}
    corpus = pick(
        pools,
        n_bob=args.corpus_bob,
        n_volka=args.corpus_volka,
        for_reco=False,
        seed_ids=reco_ids | local_eligible,
    )
    corpus_ids = {m["id"] for m in corpus}
    for m in reco:
        if m["id"] not in corpus_ids:
            corpus.append(m)
            corpus_ids.add(m["id"])
    # trim per channel if overshot
    trimmed: list[dict] = []
    for ch, n in (("bob", args.corpus_bob), ("volka", args.corpus_volka)):
        sub = [m for m in corpus if m["channel"] == ch]
        keep = [m for m in sub if m["id"] in reco_ids]
        rest = [m for m in sub if m["id"] not in reco_ids]
        rest.sort(key=lambda m: -score(m, Counter(), for_reco=False))
        trimmed.extend((keep + rest)[:n])
    corpus = trimmed
    assert reco_ids <= {m["id"] for m in corpus}

    reco_out = sorted(
        (row_out(m) for m in reco),
        key=lambda x: (0 if x["channel"] == "bob" else 1, x["title"].lower()),
    )
    corpus_out = sorted(
        (row_out(m) for m in corpus),
        key=lambda x: (0 if x["channel"] == "bob" else 1, x["title"].lower()),
    )
    _TMP.mkdir(parents=True, exist_ok=True)
    (_TMP / "yt_en_srt_whitelist_reco50.json").write_text(
        json.dumps(reco_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (_TMP / "yt_en_srt_whitelist_corpus100.json").write_text(
        json.dumps(corpus_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (_TMP / "yt_en_srt_whitelist_curated50.json").write_text(
        json.dumps(reco_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    # Committed copies (tmp/ is gitignored)
    committed = _TOOLS / "whitelists"
    committed.mkdir(parents=True, exist_ok=True)
    (committed / "reco50.json").write_text(
        json.dumps(reco_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (committed / "corpus100.json").write_text(
        json.dumps(corpus_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (committed / "curated50.json").write_text(
        json.dumps(reco_out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    hours_r = sum(x["duration"] for x in reco_out) / 3600
    hours_c = sum(x["duration"] for x in corpus_out) / 3600
    print(
        f"reco={len(reco_out)} local={sum(1 for x in reco_out if x['local'])} "
        f"hours={hours_r:.2f} oss~{hours_r * 0.43:.1f}GB"
    )
    print(
        f"corpus={len(corpus_out)} local={sum(1 for x in corpus_out if x['local'])} "
        f"hours={hours_c:.2f} oss~{hours_c * 0.43:.1f}GB"
    )
    print(f"wrote {_TMP / 'yt_en_srt_whitelist_reco50.json'}")
    print(f"wrote {_TMP / 'yt_en_srt_whitelist_corpus100.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
