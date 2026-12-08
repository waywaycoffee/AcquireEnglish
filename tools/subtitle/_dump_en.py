import re
from pathlib import Path

BASE = Path(__file__).resolve().parent / "cache" / "missing_subs"
EN = BASE / "oss-course-minecraft-easy-english-03-video.en.srt"
raw = EN.read_text(encoding="utf-8-sig")
blocks = [b for b in re.split(r"\n\s*\n", raw.strip()) if b.strip()]
for b in blocks:
    lines = b.strip().splitlines()
    print(lines[0].strip() + "\t" + " ".join(l.strip() for l in lines[2:]))
