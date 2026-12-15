"""Keep verified question content independently of replaceable OCR output."""

from collections import Counter
import hashlib
import json
import os
import tempfile


def gradable(row):
    keys = [option["key"] for option in row.get("options") or []]
    return not row.get("needs_review") and len(set(keys)) == len(keys) and row.get("answer") in keys


def identity(row):
    # Include all displayed evidence. A changed OCR result requires a fresh review.
    return json.dumps([
        row.get(field) for field in (
            "paper", "section", "source_page", "question_page", "stem_group",
            "q_no", "stem", "options", "passage",
        )
    ], ensure_ascii=False, sort_keys=True)


def write_rows(path, rows):
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                     prefix=".answers-", delete=False) as handle:
        temporary = handle.name
        try:
            for row in rows:
                handle.write(json.dumps(row, ensure_ascii=False) + "\n")
            handle.flush()
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)


def preserve(pdf, existing, fresh):
    with pdf.open("rb") as handle:
        digest = hashlib.file_digest(handle, "sha256").hexdigest()
    ledger = pdf.with_suffix(".verified-answers.jsonl")
    saved = {}
    if ledger.is_file():
        for line in ledger.read_text(encoding="utf-8").splitlines():
            record = json.loads(line)
            if record["pdf_sha256"] == digest:
                saved[identity(record["question"])] = record["question"]
            else:
                raise ValueError(f"试卷文件已改变，需单独复核：{pdf.name}")
    for rows in (existing, fresh):
        counts = Counter(map(identity, rows))
        for row in rows:
            key = identity(row)
            if counts[key] == 1 and gradable(row):
                if key in saved and saved[key]["answer"] != row["answer"]:
                    raise ValueError(f"已核准答案冲突：{pdf.name} 第 {row['q_no']} 题")
                saved[key] = row
    if saved:
        write_rows(ledger, ({"pdf_sha256": digest, "question": row} for row in saved.values()))

    counts = Counter(map(identity, fresh))
    for row in fresh:
        key = identity(row)
        if counts[key] == 1 and key in saved:
            verified = saved[key]
            row["answer"] = verified["answer"]
            row["needs_review"] = False
            row.pop("review_reason", None)
            for field in ("answer_page", "answer_evidence"):
                if field in verified:
                    row[field] = verified[field]
        elif counts[key] > 1:
            row.update(answer="", needs_review=True)
    return len(saved)
