"""Filter catalog to a package and clear subtitle flags (bypass pick_items skip)."""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = Path(sys.argv[1])
PKG = sys.argv[2]
DST = Path(sys.argv[3])

data = json.loads(SRC.read_text(encoding="utf-8"))
picked = []
for item in data.get("items", []):
    pkg = item.get("package_id") or item.get("series_id")
    if pkg == PKG and (item.get("video_rel") or "").endswith(".mp4"):
        item = dict(item)
        item["subtitle_langs"] = []
        item["en_status"] = "missing"
        item["zh_status"] = "missing"
        picked.append(item)

DST.write_text(
    json.dumps({"items": picked}, ensure_ascii=False, indent=2), encoding="utf-8"
)
print(f"{PKG}: {len(picked)} 条 -> {DST}")
