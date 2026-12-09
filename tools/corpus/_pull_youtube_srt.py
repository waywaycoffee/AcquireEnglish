"""Turn local Bob/Volka .en.srt files into capped complete sentences."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from ingest_libraries import usable_sentence

CACHE = ROOT / "tools" / "word_clips" / "cache" / "samples"
WHITELIST = ROOT / "tools" / "word_clips" / "data" / "yt_en_srt_whitelist_corpus100.json"
OUT = Path(__file__).with_name("youtube_lines.jsonl")
TAG = re.compile(r"<[^>]+>")
TS = re.compile(r"(?P<h>\d{2}):(?P<m>\d{2}):(?P<s>\d{2}),(?P<ms>\d{3})")


def seconds(raw: str) -> float:
    match = TS.search(raw)
    if not match:
        return 0.0
    return (
        int(match.group("h")) * 3600
        + int(match.group("m")) * 60
        + int(match.group("s"))
        + int(match.group("ms")) / 1000
    )


def cues(path: Path) -> list[tuple[float, str]]:
    found: list[tuple[float, str]] = []
    for block in re.split(r"\n\s*\n", path.read_text(encoding="utf-8", errors="ignore").strip()):
        lines = [line.strip() for line in block.splitlines() if line.strip()]
        if lines and lines[0].isdigit():
            lines = lines[1:]
        if not lines or "-->" not in lines[0]:
            continue
        text = TAG.sub("", " ".join(lines[1:]))
        text = " ".join(text.split())
        if text and not text.startswith("["):
            found.append((seconds(lines[0]), text))
    return found


def sentences(path: Path) -> list[tuple[float, str]]:
    buf: list[str] = []
    start = 0.0
    found: list[tuple[float, str]] = []
    for stamp, text in cues(path):
        if not buf:
            start = stamp
        buf.append(text)
        joined = " ".join(buf).strip()
        if joined[-1:] in ".?!":
            if usable_sentence(joined):
                found.append((start, joined))
            buf = []
            if len(found) >= 16:
                break
    return found


def main() -> None:
    titles = {
        row["id"]: row.get("title") or row["id"]
        for row in json.loads(WHITELIST.read_text(encoding="utf-8"))
    }
    rows = []
    for folder in ("bob", "volka"):
        directory = CACHE / folder
        if not directory.is_dir():
            continue
        for path in sorted(directory.glob("*.en.srt")):
            video_id = path.name[: -len(".en.srt")]
            for start, sentence in sentences(path):
                rows.append({
                    "channel": folder,
                    "video_id": video_id,
                    "title": titles.get(video_id, video_id),
                    "start": round(start, 3),
                    "en": sentence,
                    "zh": "",
                })
    OUT.write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows), encoding="utf-8")
    print(len(rows), OUT)


if __name__ == "__main__":
    main()
