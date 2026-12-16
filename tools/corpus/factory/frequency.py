"""Compute local evidence without exporting sentences. Frequency attaches to a phrase, not a sense."""
from collections import Counter
import json


def count(sentences, phrases):
    seen = set()
    freq = Counter()
    for _, tokens in sentences:
        words = tuple(t[1].lower() for t in tokens)
        if words in seen:
            continue
        seen.add(words)
        found = set()
        for form in (words, tuple(t[-1].lower() for t in tokens)):
            for i in range(len(form)):
                for end in range(i + 2, min(i + 5, len(form)) + 1):
                    phrase = " ".join(form[i:end])
                    if phrase in phrases:
                        found.add(phrase)
        freq.update(found)
    return len(seen), freq


def verify(manifest, syntax):
    phrases = {r["phrase"] for r in manifest.values()}
    if len(phrases)!=len(manifest):
        raise ValueError("同一表达重复入选")
    n,freq = count(map(json.loads,syntax),phrases)
    for r in manifest.values():
        if freq[r["phrase"]]!=r["local_hits"] or not freq[r["phrase"]]:
            raise ValueError(r["phrase"])
    return dict(sentences=n,phrases=len(phrases),minimum=min(freq.values()),maximum=max(freq.values()))


if __name__=="__main__":
    from . import doubao
    import argparse
    from pathlib import Path
    parser=argparse.ArgumentParser()
    parser.add_argument("--batch",required=True)
    parser.add_argument("syntax",type=Path)
    args=parser.parse_args()
    doubao.select_batch(args.batch)
    with args.syntax.open(encoding="utf8") as f:
        print(verify(json.loads((doubao.PRIVATE/"manifest.json").read_text()),f))
