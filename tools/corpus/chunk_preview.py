"""Build a local-only review bundle. Never writes the approved release or deploys."""

import argparse
import csv
from collections import Counter
from pathlib import Path

from tools.corpus import chunk_factory as factory

BATCH = factory.CONFIG / "batch300.psv"


def read_cards(path):
    with path.open(encoding="utf8") as stream:
        for n, parts in enumerate(
            csv.reader(stream, delimiter="|", quoting=csv.QUOTE_NONE), 1
        ):
            if len(parts) != 5:
                raise ValueError(f"{path}:{n} expected five fields")
            scene, gloss, setup, line, question = parts
            matches = factory.SPAN.findall(line)
            if len(matches) != 1:
                raise ValueError(f"{path}:{n} expected one blank")
            phrase = factory.canonical(matches[0])
            yield {
                "id": "b300." + factory.key(phrase)[:16],
                "phrase": phrase,
                "scene": scene,
                "gloss": gloss,
                "setup": setup,
                "line": line,
                "question": question,
                "status": "draft",
            }


def build(queue, reviewed, drafts):
    evidence = {x["phrase"]: x for x in queue}
    reviewed = list(reviewed)
    used = {x["phrase"] for x in reviewed}
    previous = factory.compile_book(queue, reviewed)["words"]
    keys = {w["senseId"] for w in previous}
    additions = []
    for card in drafts:
        if card["status"] != "draft" or card["phrase"] in used:
            raise ValueError("duplicate, reviewed or non-draft: " + card["phrase"])
        word = factory.validate(card, evidence)
        if word["senseId"] in keys:
            raise ValueError("duplicate ID")
        used.add(card["phrase"])
        keys.add(word["senseId"])
        additions.append(word)
    for field in ["setup", "example", "question"]:
        counts = Counter(x[field].casefold() for x in previous + additions)
        if duplicates := ([k for k, v in counts.items() if v > 1]):
            raise ValueError(f"duplicate {field}: {duplicates}")
    book = factory.snapshot(previous + additions)
    book["reviewOnly"] = True
    return book, additions


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        type=Path,
        default=Path.home() / ".acquireenglish/chunk-factory/review300",
    )
    out = parser.parse_args().out
    queue, _ = factory.scan(out / "analysis")
    decisions = list(factory.jsonl(factory.CONFIG / "reviewed.jsonl"))
    book, extra = build(queue, decisions, read_cards(BATCH))
    scenes = Counter(w["topic"] for w in extra)
    if len(book["words"]) != 270 or scenes != {"校园": 82, "家庭": 82, "出行": 82}:
        raise ValueError(f"Unexpected course size or balance: {scenes}")
    evidence = {x["phrase"]: x for x in queue}
    records = [
        dict(w, count=evidence[w["word"]]["count"], ref=evidence[w["word"]]["ref"])
        for w in extra
    ]
    template = (factory.CONFIG / "review.html").read_text(encoding="utf8")
    payload = factory.dump({"version": book["version"], "cards": records}).replace(
        "<", r"\u003c"
    )
    factory.atomic(out / "review.html", template.replace("__DATA__", payload))
    factory.atomic(out / "draft.json", factory.dump(book) + "\n")
    print(out, scenes, book["version"])


if __name__ == "__main__":
    main()
