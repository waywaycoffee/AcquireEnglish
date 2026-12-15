"""Preserve existing approvals and review explicit answer groups in existing papers."""

import argparse
import json
from pathlib import Path

from answer_book import verify_groups
from english_materials import load_questions, prepare
from verified_answers import gradable, preserve, write_rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--count", type=int, default=80)
    args = parser.parse_args()
    source = args.source.resolve(strict=True)
    output = args.output.resolve(strict=True)
    for pdf in sorted(source.rglob("*")):
        if pdf.name.startswith(".") or pdf.is_symlink() or pdf.suffix.lower() != ".pdf":
            continue
        sidecar = pdf.with_suffix(".questions.jsonl")
        if not sidecar.is_file():
            continue
        existing = sidecar.read_bytes()
        rows = load_questions(sidecar)
        preserve(pdf, rows, rows)
        approved = verify_groups(rows)
        preserved = preserve(pdf, [], rows)
        if existing != sidecar.read_bytes():
            raise RuntimeError(f"试题文件在批处理期间改变：{sidecar}")
        write_rows(sidecar, rows)
        print(json.dumps({
            "source": str(pdf.relative_to(source)),
            "preserved": preserved,
            "batch_approved": approved,
            "gradable": sum(map(gradable, rows)),
            "review": sum(not gradable(row) for row in rows),
        }, ensure_ascii=False))
    prepare(source, output, args.count, 20261215)


if __name__ == "__main__":
    main()
