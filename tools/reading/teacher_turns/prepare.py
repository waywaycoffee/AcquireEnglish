"""Prepare reviewed, de-identified teacher turns offline. Never ingest recordings."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re

MOVES = "recall wait hint model expand follow answer recast finish".split()
FIELDS = {"lesson", "move", "context", "child", "teacher", "rights", "reviewed"}
PRIVATE = re.compile(r"@|https?://|\d{6}|(?:my name is|i live at)\s+", re.I)


def prepare(rows):
    lessons, seen, result = {}, {}, []
    for i, row in enumerate(rows, 1):
        if (not isinstance(row, dict) or set(row) != FIELDS
                or row["rights"] not in ("authorized", "synthetic")
                or row["reviewed"] is not True
                or row["move"] not in MOVES
                or not isinstance(row["lesson"], str)
                or not re.fullmatch("[a-f0-9]{16,64}", row["lesson"])):
            raise ValueError(f"row {i}: check schema, source rights and human review")
        for key in ("context", "child", "teacher"):
            value = row[key]
            if (not isinstance(value, str) or not value.strip() or len(value) > 400
                    or PRIVATE.search(value)):
                raise ValueError(f"row {i}: check {key} for length or personal information")
        questions = len(re.findall("[?？]", row["teacher"]))
        if questions > 1 or (questions and row["move"] in ("finish", "wait")):
            raise ValueError(f"row {i}: multiple questions or an open ending")
        key = tuple(" ".join(row[k].lower().split()) for k in ("context", "child"))
        if key in seen:
            if seen[key] != (row["move"], row["teacher"]):
                raise ValueError(f"row {i}: conflicting labels, review manually")
            continue
        seen[key] = row["move"], row["teacher"]
        lesson = row["lesson"]
        lessons[lesson] = sha256(lesson.encode()).hexdigest()
        result.append((lesson, row))
    if len(lessons) < 2:
        raise ValueError("need at least two independent lessons for holdout evaluation")
    holdout = set(sorted(lessons, key=lessons.get)[:max(1, len(lessons) // 5)])
    splits = {"train": [], "eval": []}
    for lesson, row in result:
        split = "eval" if lesson in holdout else "train"
        splits[split].append({"messages": [
            {"role": "system", "content": "Teach spoken English. One short turn. Move: " + row["move"]},
            {"role": "user", "content": json.dumps({"context": row["context"], "child": row["child"]}, ensure_ascii=False)},
            {"role": "assistant", "content": row["teacher"]},
        ]})
    return splits, Counter(row["move"] for _, row in result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with args.source.open(encoding="utf-8") as source:
        splits, counts = prepare(json.loads(line) for line in source if line.strip())
    args.output.mkdir(mode=0o700, parents=True, exist_ok=False)
    for name, records in splits.items():
        with (args.output / (name + ".jsonl")).open("x", encoding="utf-8") as out:
            for record in records:
                print(json.dumps(record, ensure_ascii=False), file=out)
    print(json.dumps({"turns": counts, "missing_moves": sorted(set(MOVES) - counts.keys()),
                      "split_sizes": {k: len(v) for k, v in splits.items()}}))
