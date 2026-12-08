"""Catalog containing only items with neither package_id nor series_id."""

import json
import sys
from pathlib import Path

SRC = Path(sys.argv[1])
DST = Path(sys.argv[2])

data = json.loads(SRC.read_text(encoding="utf-8"))
picked = []
for item in data.get("items", []):
    if item.get("package_id") or item.get("series_id"):
        continue
    if not (item.get("video_rel") or "").endswith(".mp4"):
        continue
    item = dict(item)
    item["subtitle_langs"] = []
    item["en_status"] = "missing"
    item["zh_status"] = "missing"
    picked.append(item)

DST.write_text(json.dumps({"items": picked}, ensure_ascii=False, indent=2), encoding="utf-8")
print(f"无包条目 {len(picked)} -> {DST}")
