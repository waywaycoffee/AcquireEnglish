"""Build an internal Flutter review snapshot from approved factory cards only."""
import hashlib
import json
import re
import sys
from pathlib import Path

from . import client, engine as e


def snapshot(export):
    rows = []
    seen = set()
    for card in export["cards"]:
        phrase = card["phrase"]
        if not re.fullmatch("[a-z']+( [a-z']+){1,7}", phrase):
            raise ValueError(phrase)
        identity = (phrase, card["gloss"])
        if identity in seen:
            raise ValueError(f"重复义项 {phrase}")
        seen.add(identity)
        for row in e.for_writer(card)["examples"]:
            if row["scene"] in e.SCENES[:3] and row["line"].count("[") == 1:
                break
        else:
            raise ValueError(f"{phrase} 需要校园、家庭或出行的连续挖空例句")
        example = e.exercise(phrase, row["line"])["english"]
        item = dict(senseId="ext.factory." + hashlib.sha256(card["senseId"].encode()).hexdigest()[:32],
                    word=phrase, gloss=card["gloss"], topic=row["scene"], setup=card["tip"],
                    line=row["line"], example=example, question=card["question"])
        if any(not field or len(field.encode("utf-16-le")) > 400 for field in item.values()):
            raise ValueError(f"{phrase} 字段超长或缺失")
        rows.append(item)
    if not rows or len({r["senseId"] for r in rows}) != len(rows):
        raise ValueError("空批次或重复 ID")
    return dict(id="chunk_studio_v1", schema=1, reviewOnly=True, license=export["license"],
                words=rows, version=hashlib.sha256(e.enc(rows).encode()).hexdigest())


if __name__ == "__main__":
    pack = snapshot(client.call("export", ids=sys.argv[2:]))
    with Path(sys.argv[1]).open("x", encoding="utf8") as f:
        json.dump(pack, f, ensure_ascii=False)
