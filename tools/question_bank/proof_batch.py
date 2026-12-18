"""Export review packets to a fresh directory. Run with python -m tools.question_bank.proof_batch DB SAMPLES OUTPUT."""
import hashlib
import json
import re
import sqlite3
import sys
from pathlib import Path

from . import items

# Text-layer sample papers with a separate numbered option grid.
GRIDS = {"ket": (4, 19, 6, 3), "pet": (5, 21, 6, 4), "fce": (1, 1, 8, 4)}


def decode(text):
    # Embedded legacy Symbol font in the B2 sample uses private-use ASCII.
    return "".join(chr(ord(c)-0xF000) if 0xF020 <= ord(c) <= 0xF07E else
                   "." if ord(c) == 0xF085 else "'" if ord(c) == 0xF092 else c
                   for c in text).strip()


def verify_grid(record, pdf, key):
    """Independently compare PDF word coordinates, printed numbers and answer page."""
    level = record["level"]
    part, start, count, width = GRIDS[level]
    if record["paper"] != 1 or record["part"] != part or len(record["items"]) != count:
        return False
    key_page = 1 if level == "fce" else 2
    answers = key[key_page-1].get_text().split()
    import pymupdf
    pages = {}
    for p in record["source"]["pages"]:
        page = pdf[p-1]
        pages[p] = [(*(pymupdf.Rect(w[:4]) * page.rotation_matrix), decode(w[4]))
                    for w in page.get_text("words") if decode(w[4])]
    labels = list("ABCD"[:width])
    for n, item in enumerate(record["items"], start):
        if item["printed_number"] != n or item["options"] != labels:
            return False
        found = [v for u, v in zip(answers, answers[1:]) if u == str(n) and v in labels]
        if len(found) != 1 or found != item["accepted"]:
            return False
        row = [str(n)]
        for label in labels:
            row.extend([label, *item["option_text"][label].split()])
        matches = []
        for p, words in pages.items():
            for x, y, _, _, token, *_ in words:
                if token == str(n):
                    line = sorted(w for w in words if abs(w[1]-y) < 3)
                    if [w[4] for w in line] == row:
                        matches.append(p)
        if len(matches) != 1 or item["page"] not in pages:
            return False
        item["option_page"] = matches[0]
        stem = item["stem"]
        if stem.count("______") != 1:
            return False
        before, after = stem.split("______")
        pattern = re.escape(before.strip()) + rf"\s*\({n}\)[._…\s]*" + re.escape(after.strip())
        text = " ".join(decode(pdf[item["page"]-1].get_text()).split())
        if len(re.findall(pattern, text)) != 1:
            return False
    record["source"]["answer_page"] = key_page
    return True


def export(db_path, samples, output):
    import pymupdf
    output.mkdir(parents=True, exist_ok=False)
    db = sqlite3.connect(db_path.resolve().as_uri() + "?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    checked = []
    for paper in db.execute("SELECT * FROM papers"):
        code, level, role = (paper[k] for k in ("code", "level", "role"))
        roles = ["reading", "listening", "speaking"]
        if level != "ket":
            roles.insert(1, "writing")
        paper_no = roles.index(role) + 1
        src = samples / f"{code}-{role}.pdf"
        if not src.exists() or hashlib.sha256(src.read_bytes()).hexdigest() != paper["source_pdf_sha256"]:
            src = samples / f"{code}-reading.pdf"
        digest = hashlib.sha256(src.read_bytes()).hexdigest()
        if digest != paper["source_pdf_sha256"]:
            raise ValueError(src.name)
        key = samples / f"{code}-keys.pdf"
        if not key.exists():
            key = samples / f"{code}-{'lk' if role == 'listening' else 'rk'}.pdf"
        if role in ("speaking", "writing"):
            key = src
        key_hash = hashlib.sha256(key.read_bytes()).hexdigest()
        for part in db.execute("SELECT * FROM parts WHERE paper_id=?", (paper["id"],)):
            idx = part["part_no"]
            r = items.skeleton(level, code, paper_no, idx)
            r["source"].update(inventory_path=paper["source_pdf_path"], sha256=digest,
                               pages=json.loads(part["page_span_json"]),
                               answer_key_path=key.name, answer_sha256=key_hash)
            qs = db.execute("SELECT * FROM questions WHERE part_id=? ORDER BY q_no",
                            (part["id"],)).fetchall()
            if part["mode"] < 0:
                r["items"][0]["subjective"] = json.loads(part["subjective_json"])
                r["source"]["answer_key_path"] = src.name
                r["source"]["answer_sha256"] = digest
            else:
                for it, q in zip(r["items"], qs, strict=True):
                    opts = json.loads(q["options_json"])
                    it.update(printed_number=q["q_no"], page=q["page"], stem=q["stem"],
                              region=json.loads(q["bbox_json"] or "[]"),
                              options=sorted(opts), option_text=opts,
                              accepted=json.loads(q["answer_variants_json"]),
                              audio_refs=json.loads(q["audio_refs_json"]))
            path = output / items.filename(code, paper_no, idx)
            if (code in {level, level+"2", "fce3", "fce4"} and paper_no == 1
                    and idx == GRIDS[level][0]):
                with pymupdf.open(src) as pdf, pymupdf.open(key) as answers:
                    if verify_grid(r, pdf, answers):
                        meta = dict(by="Codex PDF grid cross-check", at=items.today(),
                                    note="PDF stem, numbered option row and separate key matched")
                        r["proofread"].update(status="passed", **meta)
                        for it in r["items"]:
                            it["proofread"].update(result="passed", **meta)
                        checked.append(path.name)
            problems = items.validate_record(r)
            if problems:
                raise ValueError(path.name, problems)
            path.write_text(json.dumps(r, indent=2, ensure_ascii=False), encoding="utf8")
    db.close()
    print("Verified", checked)


if __name__ == "__main__":
    export(*map(Path, sys.argv[1:]))
