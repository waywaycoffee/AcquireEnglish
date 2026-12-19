#!/usr/bin/env python3
"""Advisory OCR cross-check for visually verified KET answer pages.

The authoritative source remains a high-resolution rendering of the answer
page.  This tool only normalizes an independent OCR cache and reports expected
answer tokens that could not be located.  It never rewrites answer keys or
auto-approves open-text variants.
"""
from __future__ import annotations

import argparse
import json
import re
import unicodedata
from pathlib import Path
from typing import Any

SCHEMA = "ket-answer-ocr-crosscheck/v1"


def norm(value: object) -> str:
    """NFKC-normalize full-width forms and retain only A-Z0-9 tokens."""
    text = unicodedata.normalize("NFKC", str(value)).upper()
    return re.sub(r"[^A-Z0-9]", "", text)


def answer_variants(answer: str) -> list[str]:
    """Return compact forms for slash-separated official answer variants."""
    result: list[str] = []
    for raw_item in str(answer).split("/"):
        item = raw_item.strip()
        if not item:
            continue
        candidates = (
            norm(item),
            norm(item.replace("(", "").replace(")", "")),
            norm(re.sub(r"\([^)]*\)", "", item)),
        )
        for candidate in candidates:
            if candidate and candidate not in result:
                result.append(candidate)
    return result


def listening_answer_block(text: str) -> str:
    """Cut a listening key page before its standalone transcript heading.

    Running headers such as "Test 1 answer key and transcript" must not be used
    as the cut point because they occur before the answer list.
    """
    match = re.search(r"(?m)^\s*transcript\s*$", text, re.IGNORECASE)
    return text if match is None else text[: match.start()]


def check_choice(question: int, answer: str, normalized_page_text: str) -> dict[str, Any]:
    needle = f"{question}{answer}"
    found = needle in normalized_page_text
    return {
        "q": question,
        "expected": answer,
        "status": "match" if found else "review",
        "matched": needle if found else None,
    }


def check_open_answer(
    question: int, answer: str, normalized_page_text: str
) -> dict[str, Any]:
    variants = answer_variants(answer)
    matched = next((item for item in variants if item in normalized_page_text), None)
    row: dict[str, Any] = {
        "q": question,
        "expected": answer,
        "normalized_variants": variants,
        "status": "match" if matched else "review",
        "matched": matched,
    }
    return row


def _check_parts(
    *,
    paper: str,
    parts: list[dict[str, Any]],
    normalized_text: str,
    choice_mode: bool,
) -> tuple[list[dict[str, Any]], dict[str, int]]:
    """Check globally numbered KET question parts.

    Reading/Writing and Listening both continue question numbers across parts.
    ``mode > 0`` denotes an option-matching part in the existing answer JSON;
    mode 0 denotes an open-text/fill-in part.
    """
    report_parts: list[dict[str, Any]] = []
    summary = {"match": 0, "review": 0}
    first_question = 1
    for part in parts:
        rows: list[dict[str, Any]] = []
        for offset, answer in enumerate(part["answers"]):
            question = first_question + offset
            is_choice = choice_mode and int(part.get("mode", 0)) > 0
            if is_choice:
                row = check_choice(question, str(answer), normalized_text)
            else:
                row = check_open_answer(question, str(answer), normalized_text)
            rows.append(row)
            summary[row["status"]] += 1
        report_parts.append(
            {"paper": paper, "part": part.get("part"), "rows": rows}
        )
        first_question += len(part["answers"])
    return report_parts, summary


def run_crosscheck(answer_visual: dict[str, Any], ocr_dir: Path) -> dict[str, Any]:
    report: dict[str, Any] = {
        "schema": SCHEMA,
        "mode": "advisory_secondary_source_only",
        "fullwidth_normalization": "NFKC plus uppercase and punctuation removal",
        "note": (
            "A review flag can be an OCR layout/recognition miss and does not "
            "override visual verification. No answer was auto-changed."
        ),
        "tests": [],
    }
    total = {"match": 0, "review": 0}

    for test_data in answer_visual["tests"]:
        test_number = test_data["test"]
        reading_page = int(test_data["reading_answer_page_index"])
        listening_page = int(
            test_data["listening_answer_and_transcript_start_index"]
        )

        reading_ocr = json.loads(
            (ocr_dir / f"p{reading_page:04d}.json").read_text(encoding="utf-8")
        )
        listening_ocr = json.loads(
            (ocr_dir / f"p{listening_page:04d}.json").read_text(encoding="utf-8")
        )
        reading_text = norm(reading_ocr.get("text", ""))
        listening_text = norm(
            listening_answer_block(listening_ocr.get("text", ""))
        )

        reading_parts, reading_summary = _check_parts(
            paper="reading_writing",
            parts=test_data["reading_use_of_english"],
            normalized_text=reading_text,
            choice_mode=True,
        )
        listening_parts, listening_summary = _check_parts(
            paper="listening",
            parts=test_data["listening"],
            normalized_text=listening_text,
            choice_mode=True,
        )
        parts = reading_parts + listening_parts
        summary = {
            "match": reading_summary["match"] + listening_summary["match"],
            "review": reading_summary["review"] + listening_summary["review"],
        }
        total["match"] += summary["match"]
        total["review"] += summary["review"]
        review_rows = [
            {"paper": part["paper"], "part": part["part"], **row}
            for part in parts
            for row in part["rows"]
            if row["status"] == "review"
        ]
        report["tests"].append(
            {
                "test": test_number,
                "reading_page": reading_page,
                "listening_page": listening_page,
                "parts": parts,
                "summary": summary,
                "review_rows": review_rows,
            }
        )

    report["summary"] = total
    report["review_count"] = total["review"]
    return report


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--answer-visual", required=True, type=Path)
    parser.add_argument("--ocr-dir", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    answer_visual = json.loads(args.answer_visual.read_text(encoding="utf-8"))
    report = run_crosscheck(answer_visual, args.ocr_dir)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(
        json.dumps(
            {
                "output": str(args.output),
                **report["summary"],
                "review_count": report["review_count"],
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
