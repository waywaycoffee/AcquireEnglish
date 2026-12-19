#!/usr/bin/env python3
"""从 video_classified_catalog.json 重新生成可读的视频目录列表（CATALOG_LIST.md）。"""
from __future__ import annotations

import html
import json
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CAT = ROOT / "services/api/data/video_classified_catalog.json"
OUT = ROOT / "tools/video/CATALOG_LIST.md"
TOPIC_LABEL = {
    "travel": "旅行", "film": "影视", "gaming": "游戏", "campus": "校园",
    "workplace": "职场", "tech": "科技", "daily_life": "日常",
}
TOPIC_ORDER = ["travel", "film", "gaming", "campus", "workplace", "tech", "daily_life"]


def human_dur(s):
    try:
        s = int(float(s or 0))
    except Exception:
        return "-"
    if not s:
        return "-"
    h, r = divmod(s, 3600)
    m, sec = divmod(r, 60)
    return f"{h}:{m:02d}:{sec:02d}" if h else f"{m}:{sec:02d}"


def sub_state(x):
    langs = x.get("subtitle_langs") or []
    if x.get("subtitle_en_rel") or "en" in langs or x.get("en_status") == "ready":
        if x.get("subtitle_zh_rel") or "zh" in langs or x.get("zh_status") == "ready":
            return "中英"
        return "英"
    return "无字幕"


def lv_label(x):
    lv = x.get("level") or "-"
    return f"{lv}(实测)" if x.get("level_status") == "measured" else f"{lv}(未测)"


def md_escape(t):
    return html.unescape(str(t or "")).replace("|", "\\|").replace("\n", " ").strip()


def main():
    data = json.loads(CAT.read_text(encoding="utf-8"))
    items = data["items"]
    def ready_of(item):
        if item.get("demo_only"):
            return False
        if str(item.get("license_status") or "") != "cleared":
            return False
        if str(item.get("source_type") or "oss") == "oss":
            if not item.get("video_rel"):
                return False
        elif not item.get("external_id"):
            return False
        flag = item.get("catalog_ready")
        return True if flag is None else bool(flag)

    all_loose = [x for x in items if not (x.get("series_id") or x.get("package_id")) and not x.get("demo_only")]
    loose = [x for x in all_loose if ready_of(x)]
    not_ready = [x for x in all_loose if not ready_of(x)]
    series = [x for x in items if x.get("series_id") or x.get("package_id")]
    demo = [x for x in items if x.get("demo_only")]
    loose_by_topic = defaultdict(list)
    multi = 0
    for x in loose:
        tags = x.get("topic_tags") or ["daily_life"]
        if len(tags) > 1:
            multi += 1
        for t in tags:
            loose_by_topic[t].append(x)

    lv_all = Counter(x.get("level") for x in items if not x.get("demo_only"))
    lv_loose = Counter(x.get("level") for x in loose)
    measured = sum(1 for x in items if x.get("level_status") == "measured")
    ready = sum(1 for x in items if x.get("catalog_ready"))
    sub_missing = sum(1 for x in loose if sub_state(x) == "无字幕")

    L = []
    L.append("# 视频目录列表（重标 + 豆包复核 + 少分类补片后）")
    L.append("")
    L.append(f"- 生成时间：{datetime.now().strftime('%Y-%m-%d %H:%M')}")
    L.append(f"- 数据来源：`services/api/data/video_classified_catalog.json`（generated_at {data.get('generated_at','-')}）")
    L.append(f"- 条目总数：{len(items)}（可播散片 {len(loose)}，未可播散片 {len(not_ready)}，系列/课程 {len(series)}，演示 {len(demo)}）")
    L.append(f"- 可播（catalog_ready）：{ready} | 等级已实测：{measured} | 可播散片缺字幕：{sub_missing}")
    L.append("")
    L.append("## 分类供给（散片）")
    L.append("")
    L.append("| 分类 | 散片数 | A0 | A1 | A2 | B1 | B2 | C1 | C2 |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    for t in TOPIC_ORDER:
        rows = loose_by_topic.get(t, [])
        c = Counter(x.get("level") for x in rows)
        L.append("| {} {} | {} | {} |".format(
            TOPIC_LABEL[t], t, len(rows),
            " | ".join(str(c.get(lv, 0)) for lv in ("A0", "A1", "A2", "B1", "B2", "C1", "C2"))))
    L.append("")
    L.append("全目录等级分布：" + " / ".join(f"{k} {lv_all[k]}" for k in ("A0", "A1", "A2", "B1", "B2", "C1", "C2") if lv_all.get(k)) + f"（散片 {len(loose)} 条中多题材标签 {multi} 条）")
    L.append("")

    for t in TOPIC_ORDER:
        rows = sorted(loose_by_topic.get(t, []), key=lambda x: (str(x.get("level") or "Z"), x.get("title") or ""))
        L.append(f"## {TOPIC_LABEL[t]}（{t}）· {len(rows)} 条")
        L.append("")
        if not rows:
            L.append("_暂无可播散片_")
            L.append("")
            continue
        L.append("| 等级 | 标题 | UP主 | 时长 | 字幕 | 能力 | BV号 / 来源 |")
        L.append("|---|---|---|---|---|---|---|")
        for x in rows:
            ext = x.get("external_id") or x.get("video_rel") or x.get("id")
            if x.get("external_id"):
                ext = f"[{ext}](https://www.bilibili.com/video/{ext})"
            L.append("| {} | {} | {} | {} | {} | {} | {} |".format(
                lv_label(x), md_escape(x.get("title")), md_escape(x.get("author") or "-"),
                human_dur(x.get("duration_sec")), sub_state(x), x.get("skill_tag") or "-", ext))
        L.append("")

    if not_ready:
        L.append(f"## 未可播散片（catalog_ready=false）· {len(not_ready)} 条")
        L.append("")
        L.append("| 等级 | 标题 | 题材 | 字幕 | BV号 / 来源 | 备注 |")
        L.append("|---|---|---|---|---|---|")
        for x in sorted(not_ready, key=lambda x: x.get("title") or ""):
            ext = x.get("external_id") or x.get("video_rel") or x.get("id")
            L.append("| {} | {} | {} | {} | {} | {} |".format(
                lv_label(x), md_escape(x.get("title")), ",".join(x.get("topic_tags") or []),
                sub_state(x), ext, md_escape((x.get("notes") or "")[:60])))
        L.append("")

    L.append("## 系列 / 课程")
    L.append("")
    groups = defaultdict(list)
    for x in series:
        key = x.get("package_id") or x.get("series_id") or "-"
        groups[key].append(x)
    L.append("| 系列/课程 | 条数 | 等级分布 | 题材 |")
    L.append("|---|---|---|---|")
    for k in sorted(groups, key=lambda k: -len(groups[k])):
        rows = groups[k]
        c = Counter(x.get("level") for x in rows)
        tp = Counter(t for x in rows for t in (x.get("topic_tags") or []))
        L.append("| {} | {} | {} | {} |".format(
            k, len(rows), " ".join(f"{lv}:{n}" for lv, n in sorted(c.items())),
            " ".join(f"{tp[t]}" for t in tp.most_common(3))))
    L.append("")
    for k in sorted(groups, key=lambda k: -len(groups[k])):
        rows = sorted(groups[k], key=lambda x: (str(x.get("episode") or ""), x.get("title") or ""))
        L.append(f"### {k}（{len(rows)} 条）")
        L.append("")
        for x in rows[:400]:
            L.append(f"- [{lv_label(x)}] {md_escape(x.get('title'))}（{human_dur(x.get('duration_sec'))}，{sub_state(x)}，{x.get('skill_tag') or '-'}）")
        L.append("")
    OUT.write_text("\n".join(L) + "\n", encoding="utf-8")
    print("wrote", OUT, OUT.stat().st_size)


if __name__ == "__main__":
    main()
