"""Build an internal Flutter review snapshot from approved factory cards only."""
import hashlib
import json
import re
from pathlib import Path

from . import client, engine as e
from .teaching import bind


def snapshot(export, scripts=None):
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
        item["skill"]=bind(card, None if scripts is None else scripts[card["senseId"]])
        rows.append(item)
    if not rows or len({r["senseId"] for r in rows}) != len(rows):
        raise ValueError("空批次或重复 ID")
    return dict(id="chunk_studio_v1", schema=1, reviewOnly=True, license=export["license"],
                words=rows, version=hashlib.sha256(e.enc(rows).encode()).hexdigest())


if __name__ == "__main__":
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument("path")
    parser.add_argument("ids",nargs="*")
    parser.add_argument("--scripts",type=Path)
    args=parser.parse_args()
    scripts=None
    if args.scripts:
        scripts={}
        for file in args.scripts.glob("*.json"):
            script=json.loads(file.read_text(encoding="utf-8-sig"))
            key=script["sourceHash"]
            if key in scripts:
                raise ValueError("重复脚本")
            scripts[key]=script
    export=client.call("export",ids=args.ids)
    if scripts is not None:
        from .teaching import distill
        scripts={c["senseId"]:scripts[e.digest(e.enc(distill(c)))] for c in export["cards"]}
    pack = snapshot(export,scripts)
    with Path(args.path).open("x", encoding="utf8") as f:
        json.dump(pack, f, ensure_ascii=False)
