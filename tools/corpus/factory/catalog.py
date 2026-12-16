"""Project only approved input columns into the private factory. Never upload examples."""

import csv
import json
from pathlib import Path


def rows(folder):
    with (folder / "queue.jsonl").open() as f:
        freq = {row["phrase"]: row["count"] for line in f if (row := json.loads(line))}
    seen = set()
    with (folder / "wordnet-senses.csv").open(encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            phrase = row["英文表达"]
            seen.add(phrase)
            yield [
                row["义项编号"],
                phrase,
                row["英文释义"],
                "oewn-2026",
                freq.get(phrase, 0),
                row["同义词集"],
            ]
    import hashlib

    for phrase in sorted(freq.keys() - seen):
        yield [
            "local." + hashlib.sha256(phrase.encode()).hexdigest()[:24],
            phrase,
            "",
            "local-candidate",
            freq[phrase],
            None,
        ]


if __name__ == "__main__":
    for row in rows(Path.home() / ".acquireenglish/chunk-factory"):
        print(json.dumps(row, ensure_ascii=False))
