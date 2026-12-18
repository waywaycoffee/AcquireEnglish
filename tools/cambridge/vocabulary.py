"""Build locally, then publish the reviewed folder on ECS using the API environment."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re

LEVELS = ("ket", "pet", "fce")
PREFIX = "exam/cambridge/v1"
WORD = re.compile(r"[a-zA-Z]+(?:[ '-][a-zA-Z]+)*")
BAD = re.compile(r"[\ufffd癿弅觐灹呿粛]|[\x00-\x1f]")


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def clean(level, rows, dictionary):
    seen = set()
    for row in rows:
        word = " ".join(row["word"].split())
        key = word.lower()
        if key in {"adj", "adv", "prep", "pron", "conj"}:
            continue
        if not WORD.fullmatch(word) or key in seen or len(word) > 60:
            continue
        meaning = row["meaning"].strip()
        if level == "fce":
            # OCR merged columns and produced broken Chinese. Match whole headwords only.
            if len(key) < 5 or key not in dictionary:
                continue
            meaning = dictionary[key][0].replace(r"\n", "\n").split("\n")[0].strip()
        if not re.search("[一-龥]", meaning) or BAD.search(meaning) or len(meaning) > 140:
            continue
        seen.add(key)
        yield [word, meaning]


def build(source, target):
    assets = Path(__file__).resolve().parents[2] / "apps/mobile/assets/dictionary"
    with gzip.open(assets / "ecdict_core.json.gz") as stream:
        dictionary = json.load(stream)["entries"]
    target.mkdir(exist_ok=True, parents=True)
    for level in LEVELS:
        raw = json.loads((source / f"{level}_vocabulary.json").read_text("utf8"))
        if raw["level"].lower() != level:
            raise ValueError(level)
        words = list(clean(level, raw["vocabulary"], dictionary))
        pack = {"schema": 1, "level": level, "words": words}
        if level == "fce":
            pack["license"] = (assets / "LICENSE-ECDICT.txt").read_text("utf8")
        (target / f"{level}.json").write_bytes(encode(pack))
        print(level, len(raw["vocabulary"]), "->", len(words))


def validate(folder):
    result = {}
    for level in LEVELS:
        data = (folder / f"{level}.json").read_bytes()
        obj = json.loads(data)
        words = obj["words"]
        if (obj["schema"] != 1 or obj["level"] != level or len(data) > 1000000
                or not 100 <= len(words) <= 5000
                or len({w.lower() for w, _ in words}) != len(words)
                or any(not WORD.fullmatch(w) or BAD.search(m) or not re.search("[一-龥]", m)
                       for w, m in words)
                or (level == "fce" and not obj.get("license"))):
            raise ValueError(f"invalid {level} pack")
        result[level] = data
    return result


def publish(folder, storage):
    packs = validate(folder)
    if not storage.oss_configured():
        raise RuntimeError("OSS is not configured")
    manifest = {}
    for level, data in packs.items():
        digest = hashlib.sha256(data).hexdigest()
        path = f"{PREFIX}/{level}-{digest}.json"
        storage.put_bytes(path, data, content_type="application/json")
        if storage.get_bytes(path) != data:
            raise RuntimeError(f"OSS verification failed: {path}")
        manifest[level] = digest
        print("verified", path)
    # Only switch readers after all three immutable packs are verified.
    index = f"{PREFIX}/index.json"
    body = encode(manifest)
    storage._bucket().put_object(storage.object_key_for_relative(index), body,
                                 headers={"Content-Type": "application/json",
                                          "Cache-Control": "no-cache"})
    if storage.get_bytes(index) != body:
        raise RuntimeError("OSS index verification failed")
    print("verified", index)


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("folder", type=Path)
    group = p.add_mutually_exclusive_group(required=True)
    group.add_argument("--build", type=Path, metavar="APP_DATABASE_V2")
    group.add_argument("--publish", action="store_true")
    args = p.parse_args()
    if args.build:
        build(args.build, args.folder)
        validate(args.folder)
    else:
        from app.services import oss_storage
        publish(args.folder, oss_storage)
