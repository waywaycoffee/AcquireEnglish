"""Offline English tagging. Requires spaCy and en_core_web_sm."""

import json
import sqlite3
import sys
from pathlib import Path


def tag(source, output):
    import spacy

    nlp = spacy.load("en_core_web_sm", exclude=["ner"])
    db = sqlite3.connect(source.resolve().as_uri() + "?mode=ro", uri=True)
    with output.open("x", encoding="utf-8") as out:
        output.chmod(0o600)
        rows = db.execute("select example_id,english from examples")
        for i, (d, k) in enumerate(
            nlp.pipe(((s, k) for k, s in rows), as_tuples=True, batch_size=160)
        ):
            print(
                json.dumps(
                    [
                        k,
                        [
                            [t.idx, t.text, t.tag_, t.dep_, t.head.i, t.lemma_]
                            for t in d
                        ],
                    ],
                    ensure_ascii=False,
                ),
                file=out,
            )
            if i % 5000 == 0:
                print(i, flush=True)
    db.close()


if __name__ == "__main__":
    tag(*map(Path, sys.argv[1:]))
