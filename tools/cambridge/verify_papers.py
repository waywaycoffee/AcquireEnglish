"""Smoke test the same public media endpoint as the app, without credentials."""
import argparse
import hashlib
import json
from pathlib import Path
import re
from urllib.request import Request, urlopen
from urllib.error import URLError

BASE = "https://acquireenglish.curlhairai.com/api/content/media/oss/exam/cambridge/papers/v1/"


def fetch(path, audio=False):
    headers = {"Range": "bytes=0-4095"} if audio else {}
    try:
        with urlopen(Request(BASE + path, headers=headers), timeout=45) as res:
            data = res.read(4096 if audio else 5000000)
            if audio and (len(data) < 1024 or not (
                data.startswith(b"ID3") or data[0] == 255 and data[1] >= 224
            )):
                raise ValueError("Invalid audio " + path)
            if path.endswith(".jpg") and (
                not data.startswith(b"\xff\xd8") or hashlib.sha256(data).hexdigest() != path[:-4]
            ):
                raise ValueError("Image mismatch " + path)
            return data
    except URLError as exc:
        raise RuntimeError(f"{path} failed ({getattr(exc, 'code', 'network')})") from None


def verify(level, output, all_sets):
    raw = fetch(level + ".json")
    data = json.loads(raw)
    count, questions, papers = {"ket": (6,55,3), "pet": (6,57,4), "fce": (4,82,4)}[level]
    if data["schema"] != 1 or data["level"] != level or len(data["sets"]) < count:
        raise ValueError(level)
    ids, pages = set(), set()
    for item in data["sets"]:
        code = item["id"]
        rows = item["papers"]
        if code in ids or len(rows) != papers or not rows[-2]["audio"]:
            raise ValueError(code)
        ids.add(code)
        score = 0
        for row in rows:
            files = row["script"].copy()
            for s in row["sections"]:
                files.extend(s["pages"])
                if s["mode"] >= 0:
                    score += len(s["keys"])
                if not all(k.strip() for k in s["keys"]):
                    raise ValueError(code)
            for names, ext in [(files,"jpg"), (row["audio"],"mp3")]:
                if any(not re.fullmatch(r"[0-9a-f]{64}\." + ext, x) for x in names):
                    raise ValueError(code)
        page = rows[0]["sections"][0]["pages"][0]
        if score != questions or page in pages:
            raise ValueError(code)
        pages.add(page)
        if all_sets or len(ids) == 1:
            fetch(page)
            fetch(rows[-2]["audio"][0], audio=True)
    if output:
        output.mkdir(parents=True, exist_ok=True)
        (output / (level + ".json")).write_bytes(raw)
    print(level, len(ids), "sets,", len(ids)*questions, "objective items", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path)
    parser.add_argument("--all-sets", action="store_true")
    parser.add_argument("--levels", nargs="+", default=["ket","pet","fce"], choices=["ket","pet","fce"])
    args = parser.parse_args()
    for level in args.levels:
        verify(level, args.output, args.all_sets)
