#!/usr/bin/env python3
"""Purge retired GK books and their shared novels. Stop API before --apply.

Run from the deployed repository with its API venv. Default is read-only.
Only IDs in gaokao_selection.json are deleted; retained books are protected.
"""
from __future__ import annotations

import argparse
import json
import sqlite3
from pathlib import Path


def purge(repo: Path, media: Path, *, apply: bool = False) -> dict:
    selection = json.loads(Path(__file__).with_name("gaokao_selection.json").read_text())
    kept = set(selection["kept_ids"])
    retired = {item["id"] for item in selection["retired"]}
    assert len(kept) == 10 and "gaokao_core" in kept
    assert not kept & retired
    root = repo / "services/api/data/syllabus"
    assert all((root / f"{bid}.json").is_file() for bid in kept)
    targets = [root / f"{bid}.json" for bid in sorted(retired)]
    result = {"book_files": sum(p.exists() for p in targets), "novels": 0, "chapters": 0, "applied": apply}
    db = media / "shared_vocab_novels/index.sqlite3"
    if db.is_file():
        with sqlite3.connect(db) as conn:
            placeholders = ",".join("?" for _ in retired)
            params = tuple(sorted(retired))
            query = f"SELECT novel_id FROM shared_novels WHERE book_id IN ({placeholders})"
            result["novels"] = conn.execute(f"SELECT count(*) FROM ({query})", params).fetchone()[0]
            result["chapters"] = conn.execute(
                f"SELECT count(*) FROM shared_novel_chapters WHERE novel_id IN ({query})", params
            ).fetchone()[0]
            if apply:
                conn.execute(f"DELETE FROM shared_novel_chapters WHERE novel_id IN ({query})", params)
                conn.execute(f"DELETE FROM shared_novels WHERE book_id IN ({placeholders})", params)
                conn.commit()
                conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
                conn.execute("VACUUM")
    if apply:
        for path in targets:
            path.unlink(missing_ok=True)
        # Clear cached catalog metadata containing the retired titles.
        (root / ".catalog-index.json").unlink(missing_ok=True)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--media", type=Path, required=True, help="API media_cache_dir")
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    print(json.dumps(purge(args.repo, args.media, apply=args.apply), ensure_ascii=False))


if __name__ == "__main__":
    main()
