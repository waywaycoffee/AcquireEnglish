#!/usr/bin/env python3
"""Write one preset companion script per corpus object.

Knowledge is copied from shared/data/seeds. Words with no sentence are skipped.
Run again after book-to-skill --mode corpus rows are merged into the seed.

  python tools/companion/build_lemma_packs.py -o services/api/data/companion_lemma_packs.jsonl
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "shared"))

import corpus_seed  # noqa: E402
from companion_pack import script_for_lemma  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "-o",
        type=Path,
        default=ROOT / "services" / "api" / "data" / "companion_lemma_packs.jsonl",
    )
    args = parser.parse_args()
    lemmas: list[str] = []
    seen: set[str] = set()
    for row in corpus_seed.load_seed("sentences"):
        key = corpus_seed.normalize_object(str(row.get("bind_object") or ""))
        if not key or key in seen:
            continue
        seen.add(key)
        lemmas.append(key)
    written = 0
    args.o.parent.mkdir(parents=True, exist_ok=True)
    with args.o.open("w", encoding="utf-8") as handle:
        for lemma in lemmas:
            script = script_for_lemma(lemma)
            if script is None:
                continue
            handle.write(json.dumps(script, ensure_ascii=False) + "\n")
            written += 1
    print(f"lemmas={len(lemmas)} packs={written} path={args.o}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
