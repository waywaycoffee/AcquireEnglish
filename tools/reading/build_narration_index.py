"""Build a text-free index of published English recordings, independent of pagination."""
import argparse
import hashlib
import json
from pathlib import Path
import re


def build(directory: Path) -> dict[str, str]:
    entries: dict[str, str] = {}
    for path in sorted(directory.glob("page-*.json")):
        for row in json.loads(path.read_text(encoding="utf-8"))["sentences"]:
            digest = row.get("hash", "")
            if not row.get("ready") or not re.fullmatch(r"[a-f0-9]{40}", digest):
                continue
            words = " ".join(re.findall(r"[a-z0-9]+", row["text"].lower()))
            if words:
                entries.setdefault(hashlib.sha256(words.encode()).hexdigest()[:24], digest)
    return entries


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directories", nargs="+", type=Path)
    for directory in parser.parse_args().directories:
        index = build(directory)
        if not index:
            raise SystemExit(f"Empty pack directory: {directory}")
        target = directory / "sentence-index-v1.json"
        tmp = target.with_suffix(".tmp")
        tmp.write_text(json.dumps({"index": index}, separators=(",", ":")), encoding="utf-8")
        tmp.replace(target)
        print(directory.name, len(index))
