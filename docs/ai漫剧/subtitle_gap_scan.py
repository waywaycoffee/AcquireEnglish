#!/usr/bin/env python3
"""AcquireEnglish 字幕缺口每日扫描。

在本地运行（依赖 SSH 免密别名 acquireenglish）：
    python3 subtitle_gap_scan.py

扫描 ECS /opt/acquireenglish/services/api/media/ 下六大板块的 srt 完整度，
输出 JSON：
  areas:      各板块 {dirs, en, zh, both}
  missing_zh: 有 en.srt 缺 zh.srt 的 BV（可由 WorkBuddy 英译中补全）
  missing_en: 有 zh.srt 缺 en.srt 的 BV（可由 ECS DashScope ASR 补全）
  empty:      完全空的 BV 目录（先 ASR 后翻译）
"""
import json
import subprocess

REMOTE_CD = "cd /opt/acquireenglish/services/api/media && python3 -"

REMOTE_CODE = r'''
import os, json
areas = {}
def scan(base, en_name, zh_name):
    if not os.path.isdir(base):
        return
    dirs = sorted(d for d in os.listdir(base) if os.path.isdir(os.path.join(base, d)))
    en = zh = both = 0
    miss_zh, miss_en, empty = [], [], []
    for d in dirs:
        p = os.path.join(base, d)
        f = set(os.listdir(p))
        hasE = en_name in f
        hasZ = zh_name in f
        en += hasE; zh += hasZ; both += hasE and hasZ
        if hasE and not hasZ: miss_zh.append(d)
        if hasZ and not hasE: miss_en.append(d)
        if not hasE and not hasZ: empty.append(d)
    areas[base] = {"dirs": len(dirs), "en": en, "zh": zh, "both": both,
                   "missing_zh": miss_zh, "missing_en": miss_en, "empty": empty}

scan("subtitles/bilibili", "en.srt", "zh.srt")
scan("course/oral_core_9000", "en.srt", "zh.srt")
scan("course/phonics_nessy", "en.srt", "zh.srt")
scan("course/british_ipa_bbc", "en.srt", "zh.srt")
scan("course/american_ipa_20", "en.srt", "zh.srt")
scan("reading/see_talk", "video.en.srt", "video.zh.srt")
print(json.dumps(areas, ensure_ascii=False))
'''

out = subprocess.run(
    ["ssh", "-o", "ConnectTimeout=10", "-o", "BatchMode=yes",
     "acquireenglish", REMOTE_CD],
    input=REMOTE_CODE, capture_output=True, text=True, timeout=120,
)
if out.returncode != 0:
    print(json.dumps({"error": out.stderr.strip() or "ssh failed", "rc": out.returncode},
                     ensure_ascii=False))
    raise SystemExit(1)

areas = json.loads(out.stdout)
bili = areas.get("subtitles/bilibili", {})
summary = {
    "scanned_at": __import__("datetime").datetime.now().isoformat(timespec="seconds"),
    "total_missing_zh": sum(len(a["missing_zh"]) for a in areas.values()),
    "total_missing_en": sum(len(a["missing_en"]) for a in areas.values()),
    "bili_missing_zh": bili.get("missing_zh", []),
    "bili_missing_en": bili.get("missing_en", []),
    "bili_empty": bili.get("empty", []),
    "areas": {k: {kk: vv for kk, vv in v.items()} for k, v in areas.items()},
}
print(json.dumps(summary, ensure_ascii=False, indent=1))
