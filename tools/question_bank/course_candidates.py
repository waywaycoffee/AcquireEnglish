"""Audit a local OpenList listing. Do not download, publish or infer rights."""
import argparse
import csv
import json
import re
from collections import Counter, defaultdict
from pathlib import Path, PurePosixPath


def classify(path):
    title = PurePosixPath(path).name
    if not title.lower().endswith(".mp4"):
        return None
    for prefix, series, pattern in (
        ("01-【新版】KET-Complete", "KET Complete", r"KET(\d+)"),
        ("02-【新版】KET-Trainer", "KET Trainer", r"L(\d+)"),
        ("01-【新版】PETComplete", "PET Complete A", r"(?:PET)?(\d+)"),
        ("05-PET考前", "PET 冲刺", r"第(\d+)讲"),
    ):
        if prefix in path:
            match = re.match(pattern, title, re.I)
            return series, "", int(match[1]) if match else 0
    if "02-【新版】PET综合" in path:
        match = re.search(r"Unit (\d+)-Lesson (\d+)", title, re.I)
        if match:
            return "PET Complete B", int(match[1]), int(match[2])
        return "PET Complete B 复习", "", 0
    return None


def audit(files):
    rows = []
    groups = defaultdict(list)
    for path, size in files:
        if not path.startswith(("KET全套资料", "PET全套资料")):
            continue
        info = classify(path)
        if not info:
            continue
        series, unit, lesson = info
        groups[series, unit].append(lesson)
        rows.append((series, unit, lesson, size, path))
    for (series, unit), numbers in sorted(groups.items()):
        duplicates = [n for n, count in Counter(numbers).items() if n and count > 1]
        end = {"KET Complete": 50, "PET Complete A": 75, "KET Trainer": 12,
               "PET 冲刺": 13}.get(series, max(numbers))
        missing = sorted(set(range(1, end + 1)) - set(numbers))
        print(series, unit, len(numbers), "重复号", duplicates, "缺号", missing,
              "无课号", numbers.count(0))
    return sorted(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("listing", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--rights-note", default="", help="本次清单的授权备注")
    args = parser.parse_args()
    rows = audit(json.loads(args.listing.read_text(encoding="utf-8"))["files"])
    if not rows:
        raise SystemExit("未匹配到课程，检查目录结构")
    with args.output.open("w", encoding="utf-8-sig", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["系列", "单元", "课号", "字节", "网盘相对路径", "核验状态",
                         "能力标签", "配套页码", "音频段落", "授权范围", "审核人"])
        for series, unit, lesson, size, path in rows:
            writer.writerow([series, unit, lesson or "", size, path,
                             "待试听" if size else "无文件大小", "", "", "", args.rights_note, ""])
    print("候选视频", len(rows), "零字节", sum(r[3] == 0 for r in rows))


if __name__ == "__main__":
    main()
