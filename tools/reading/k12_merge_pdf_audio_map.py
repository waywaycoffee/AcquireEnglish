"""Merge generated page maps into ECS book.json files and fill gaps."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

MAP_DIR = Path(r"D:\AcquireEnglish\tmp\k12_page_maps")
HOST = "root@8.163.45.100"
REMOTE_ROOT = "/opt/acquireenglish/services/api/media/reading/k12"


def fill_gaps(page_to_seq: dict[str, int], page_count: int) -> dict[str, int]:
    nums = {int(k): int(v) for k, v in page_to_seq.items()}
    if not nums:
        return {}
    first_page = min(nums)
    first_seq = nums[first_page]
    last_seq = None
    out: dict[str, int] = {}
    for p in range(1, page_count + 1):
        if p in nums:
            last_seq = nums[p]
            out[str(p)] = last_seq
        elif p < first_page:
            out[str(p)] = first_seq
        elif last_seq is not None:
            out[str(p)] = last_seq
    return out


def main() -> None:
    for path in sorted(MAP_DIR.glob("*.page_map.json")):
        payload = json.loads(path.read_text(encoding="utf-8"))
        book_id = payload["book_id"]
        page_count = int(payload.get("page_count") or 0)
        page_to_seq = fill_gaps(payload.get("page_to_seq") or {}, page_count)
        seq_to_start = payload.get("seq_to_start_page") or {}
        print(book_id, "mapped", len(page_to_seq), "/", page_count)

        remote_book = f"{REMOTE_ROOT}/{book_id}/book.json"
        local_book = MAP_DIR / f"{book_id}.book.json"
        subprocess.run(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                f"{HOST}:{remote_book}",
                str(local_book),
            ],
            check=True,
        )
        book = json.loads(local_book.read_text(encoding="utf-8"))
        book["page_to_seq"] = page_to_seq
        book["seq_to_start_page"] = {
            str(k): int(v) for k, v in seq_to_start.items()
        }
        book["page_count"] = page_count
        local_book.write_text(
            json.dumps(book, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        subprocess.run(
            [
                "scp",
                "-o",
                "BatchMode=yes",
                str(local_book),
                f"{HOST}:{remote_book}",
            ],
            check=True,
        )
        print("  uploaded", remote_book)


if __name__ == "__main__":
    main()
