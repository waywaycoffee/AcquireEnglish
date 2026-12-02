#!/usr/bin/env python3
"""Generate stratified real-word seed + English-like pseudoword pool for Yes/No vocab test."""

from __future__ import annotations

import json
import random
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "services" / "api" / "data" / "vocab_test"


def layer_for_rank(rank: int) -> str | None:
    if rank <= 0 or rank > 20000:
        return None
    if rank <= 1000:
        return "0-1000"
    if rank <= 3000:
        return "1001-3000"
    if rank <= 6000:
        return "3001-6000"
    if rank <= 10000:
        return "6001-10000"
    return "10001-20000"


def fetch_real_words() -> list[dict]:
    words_by_layer: dict[str, dict[str, int]] = defaultdict(dict)
    url = (
        "https://acquireenglish.curlhairai.com/api/public-lexicon/placement"
        "?per_band=40"
    )
    for _ in range(12):
        with urllib.request.urlopen(url, timeout=30) as resp:
            bands = json.load(resp)
        for band in bands:
            for item in band.get("items") or []:
                word = (item.get("word") or "").strip().lower()
                rank = int(item.get("rank") or 0)
                layer = layer_for_rank(rank)
                if layer is None:
                    continue
                if not word.isalpha() or not (3 <= len(word) <= 14):
                    continue
                words_by_layer[layer][word] = rank
    real: list[dict] = []
    for layer, mapping in words_by_layer.items():
        for word, rank in mapping.items():
            real.append({"word": word, "rank": rank, "layer": layer})
    real.sort(key=lambda row: row["rank"])
    return real


def generate_pseudos(real_set: set[str], target: int = 2000) -> list[str]:
    common = (
        "the and for are but not you all can had her was one our out day get "
        "has him his how man new now old see two way who boy did its let put "
        "say she too use dad mom"
    ).split()
    blocked = set(real_set)
    blocked.update(common)

    onsets = [
        "b",
        "bl",
        "br",
        "c",
        "ch",
        "cl",
        "cr",
        "d",
        "dr",
        "f",
        "fl",
        "fr",
        "g",
        "gl",
        "gr",
        "h",
        "j",
        "k",
        "l",
        "m",
        "n",
        "p",
        "pl",
        "pr",
        "qu",
        "r",
        "s",
        "sc",
        "sh",
        "sk",
        "sl",
        "sm",
        "sn",
        "sp",
        "st",
        "sw",
        "t",
        "th",
        "tr",
        "tw",
        "v",
        "w",
        "y",
        "z",
    ]
    nuclei = ["a", "e", "i", "o", "u", "ai", "ea", "ee", "oa", "oo", "ou", "au", "oi"]
    codas = [
        "",
        "b",
        "d",
        "f",
        "g",
        "k",
        "l",
        "m",
        "n",
        "p",
        "r",
        "s",
        "t",
        "x",
        "ck",
        "ch",
        "sh",
        "th",
        "ng",
        "st",
        "nd",
        "nt",
        "mp",
        "ft",
        "sk",
        "sp",
    ]

    rng = random.Random(42)
    pseudos: list[str] = []
    seen = set(blocked)
    real_list = list(real_set)
    attempts = 0
    while len(pseudos) < target and attempts < 300_000:
        attempts += 1
        word = (
            rng.choice(onsets) + rng.choice(nuclei) + rng.choice(codas)
        ).lower()
        if not (3 <= len(word) <= 10) or word in seen:
            continue
        too_close = False
        for rw in real_list:
            if abs(len(rw) - len(word)) > 1:
                continue
            if (
                len(rw) >= 5
                and len(word) >= 5
                and rw[:3] == word[:3]
                and rw[-2:] == word[-2:]
                and len(rw) == len(word)
            ):
                too_close = True
                break
            if len(rw) == len(word):
                diff = sum(a != b for a, b in zip(rw, word))
                if diff <= 1:
                    too_close = True
                    break
        if too_close:
            continue
        seen.add(word)
        pseudos.append(word)
    return pseudos


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    real = fetch_real_words()
    counts: dict[str, int] = defaultdict(int)
    for row in real:
        counts[row["layer"]] += 1
    print("real words", len(real), dict(counts))
    pseudos = generate_pseudos({row["word"] for row in real}, target=2000)
    print("pseudos", len(pseudos))
    (OUT / "real_words_seed.json").write_text(
        json.dumps(real, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    (OUT / "pseudowords.json").write_text(
        json.dumps(pseudos, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print("wrote", OUT)


if __name__ == "__main__":
    main()
