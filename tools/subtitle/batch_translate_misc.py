"""Batch: for every catalog item whose .en.srt exists but .zh.srt does not,
translate via DashScope and push to OSS."""

import json
import os
import subprocess
import sys

CAT = "/opt/acquireenglish/tools/subtitle/cache/catalog_misc.json"
SCRIPT = "/opt/acquireenglish/tools/subtitle/translate_srt_dashscope.py"
MEDIA = "/opt/acquireenglish/services/api/media"

sys.path.insert(0, "/opt/acquireenglish/services/api")
from app.services import oss_storage  # noqa: E402

items = json.load(open(CAT, encoding="utf-8"))["items"]
todo, skip = [], 0
for it in items:
    rel = it["video_rel"]
    stem = rel[:-4]
    if not os.path.exists(os.path.join(MEDIA, stem + ".en.srt")):
        continue
    if oss_storage.object_exists(stem + ".zh.srt"):
        skip += 1
        continue
    todo.append(rel)

print(f"待译制 {len(todo)} 条，已存在 {skip} 条")
for i, rel in enumerate(todo, 1):
    print(f"[{i}/{len(todo)}] {rel}", flush=True)
    r = subprocess.run([sys.executable, SCRIPT, rel], capture_output=True, text=True)
    print("   " + (r.stdout or r.stderr).strip().replace("\n", " "), flush=True)
