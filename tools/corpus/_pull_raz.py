"""Print capped RAZ page sentences from the ECS tapbook cache. Run on the ECS."""
import json
import re
from pathlib import Path

ROOT = Path("/opt/acquireenglish/services/api/media/reading/tapbooks")
WORD = re.compile(r"[A-Za-z']+")
FINITE = re.compile(
    r"\b(am|is|are|was|were|be|been|have|has|had|do|does|did|can|could|will|would|shall|should)\b",
    re.I,
)


def clean(text: str) -> str:
    return " ".join(text.replace("\n", " ").split())


def keep(sentence: str, title: str) -> bool:
    words = WORD.findall(sentence)
    if not (3 <= len(words) <= 24):
        return False
    if sentence.lower().strip(".!? ") == title.lower().strip(".!? "):
        return False
    if sentence[-1] not in ".?!" and not FINITE.search(sentence):
        return False
    return True


for path in sorted(ROOT.glob("raz-*/book.json")):
    data = json.loads(path.read_text(encoding="utf-8"))
    title = str(data.get("title") or path.parent.name)
    level = str(data.get("raz_level") or data.get("level") or "A")
    kept = 0
    for page in data.get("pages") or []:
        en = clean(str(page.get("enText") or ""))
        zh = clean(str(page.get("zhText") or ""))
        if not keep(en, title):
            continue
        if en[-1] not in ".?!":
            en += "."
        print(json.dumps({
            "book_id": data.get("book_id") or path.parent.name,
            "title": title,
            "raz_level": level,
            "en": en,
            "zh": zh,
        }, ensure_ascii=False))
        kept += 1
        if kept >= 8:
            break
