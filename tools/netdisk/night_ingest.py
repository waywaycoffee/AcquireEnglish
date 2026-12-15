#!/usr/bin/env python3
"""夜间批量拆卷：把英语资料目录里的试卷逐个入库，可中断续跑。

处理顺序：有文字层的雅思官方样题直接按答案页拆；扫描卷先本地 OCR（macOS
Vision，中文模型），再按选项结构整理成题库行。所有扫描卷题目都标记
needs_review：可以作答，但不自动判分，因为没有官方答案。

每轮结束后重建 papers.jsonl / questions.jsonl / practice.html，并检查是否有新
下载的试卷。用法：

  services/api/.venv/bin/python tools/netdisk/night_ingest.py \
      --source "/Volumes/HIKVISION/AcquireEnglish/英语资料" \
      --output "/Volumes/HIKVISION/AcquireEnglish/处理结果" \
      --job "/Volumes/HIKVISION/AcquireEnglish/处理结果/夜间拆题-20261215" \
      --until 08:00 --interval 10
"""

import argparse
import datetime as dt
import json
import platform
import re
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import english_materials
import scan_paper
from ielts_reading import split_booklet

EXAM = english_materials.EXAM
ROOT = Path(__file__).resolve().parents[2]
SWIFT = Path(__file__).resolve().parent / "vision_ocr.swift"


def log(job, message):
    line = f"[{dt.datetime.now():%Y-%m-%d %H:%M:%S}] {message}"
    print(line, flush=True)
    with (job / "ingest.log").open("a", encoding="utf-8") as handle:
        handle.write(line + "\n")


def compile_ocr(job):
    if platform.system() != "Darwin":
        return None
    binary = job / "bin" / "vision-ocr"
    if binary.exists() and binary.stat().st_mtime >= SWIFT.stat().st_mtime:
        return binary
    binary.parent.mkdir(parents=True, exist_ok=True)
    sdk = subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], capture_output=True, text=True).stdout.strip()
    command = [
        "xcrun", "--sdk", "macosx", "swiftc", "-O", "-sdk", sdk,
        "-target", f"arm64-apple-macosx15.0", "-module-cache-path", str(job / "module-cache"),
        str(SWIFT), "-o", str(binary),
    ]
    subprocess.run(command, check=True, capture_output=True)
    return binary


def exam_pdfs(source):
    for path in sorted(source.rglob("*.pdf")):
        if path.name.startswith(".") or path.is_symlink():
            continue
        relative = path.relative_to(source).as_posix()
        if EXAM.search(relative) or relative.split("/")[0] in {"IELTS", "KET", "PET", "TOEFL"}:
            yield path, relative


def slug(name):
    return re.sub(r"[^\w\u4e00-\u9fff]+", "-", name)[:60].strip("-")


def ocr_pages(path, job, binary):
    """逐页渲染并用本地 Vision 识别，已识别的页直接复用。"""
    import pymupdf

    folder = job / "pages" / slug(path.stem)
    texts = job / "ocr" / slug(path.stem)
    folder.mkdir(parents=True, exist_ok=True)
    texts.mkdir(parents=True, exist_ok=True)
    with pymupdf.open(path) as document:
        for index, page in enumerate(document, 1):
            target = folder / f"page-{index:03d}.png"
            if not target.exists():
                page.get_pixmap(dpi=200).save(target)
        total = len(document)
    subprocess.run([str(binary), str(folder), str(texts)], check=True)
    pages = []
    for index in range(1, total + 1):
        target = texts / f"page-{index:03d}.txt"
        pages.append((index, target.read_text(encoding="utf-8", errors="ignore") if target.exists() else ""))
    return pages


def ingest_one(path, relative, job, binary, report):
    import pymupdf

    entry = {"source": relative, "pages": 0, "questions": 0, "kind": "", "issues": []}
    with pymupdf.open(path) as document:
        entry["pages"] = len(document)
        text_chars = sum(len(page.get_text().strip()) for page in document)
        rows, issues = split_booklet(document)
        if rows:
            entry["kind"] = "ielts_text"
    if not rows:
        if text_chars >= 30 * entry["pages"]:
            with pymupdf.open(path) as document:
                pages = [(index, page.get_text()) for index, page in enumerate(document, 1)]
            entry["kind"] = "text_paper"
        else:
            if binary is None:
                entry["issues"].append("缺少本地 OCR 能力，扫描卷无法拆题")
                report.append(entry)
                return entry
            entry["kind"] = "scan_ocr"
            pages = ocr_pages(path, job, binary)
            (job / "ocr" / f"{slug(path.stem)}.txt").write_text(
                "\n\n".join(f"===== 第 {index} 页 =====\n{text}" for index, text in pages),
                encoding="utf-8",
            )
        rows, issues = scan_paper.extract(pages)
    seen, unique = set(), []
    for row in rows:
        key = (row.get("section", ""), row.get("q_no"), row["stem"],
               tuple(option["text"] for option in row.get("options") or []))
        if key in seen:
            continue
        seen.add(key)
        unique.append(row)
    entry["questions"] = len(unique)
    entry["issues"].extend(issues)
    if unique:
        sidecar = path.with_suffix(".questions.jsonl")
        with sidecar.open("w", encoding="utf-8") as handle:
            for row in unique:
                handle.write(json.dumps(row, ensure_ascii=False) + "\n")
    report.append(entry)
    return entry


def rebuild(source, output, job):
    import io
    from contextlib import redirect_stdout

    buffer = io.StringIO()
    with redirect_stdout(buffer):
        english_materials.prepare(source, output, 10, 20261215)
    log(job, "重建试卷库：" + buffer.getvalue().strip())
    summary = {}
    papers = output / "papers.jsonl"
    if papers.exists():
        for line in papers.read_text(encoding="utf-8").splitlines():
            if line.strip():
                row = json.loads(line)
                summary[row["source"]] = row
    return summary


def within_deadline(until):
    now = dt.datetime.now()
    target = now.replace(hour=until, minute=0, second=0, microsecond=0)
    if target <= now:
        target += dt.timedelta(days=1)
    return now < target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--job", type=Path, required=True)
    parser.add_argument("--until", default="08:00")
    parser.add_argument("--interval", type=int, default=10, help="检查间隔（分钟）")
    args = parser.parse_args()

    source, output, job = args.source.resolve(), args.output.resolve(), args.job.resolve()
    job.mkdir(parents=True, exist_ok=True)
    hour = int(args.until.split(":")[0])
    binary = compile_ocr(job)
    log(job, f"夜间拆卷启动，源目录 {source}，OCR={'可用' if binary else '不可用'}，截止 {args.until}")

    report_path = job / "report.json"
    while True:
        report = []
        pending = []
        for path, relative in exam_pdfs(source):
            sidecar = path.with_suffix(".questions.jsonl")
            if sidecar.exists() and sidecar.stat().st_mtime >= path.stat().st_mtime:
                continue
            pending.append(relative)
            started = time.time()
            entry = ingest_one(path, relative, job, binary, report)
            log(job, f"{relative}：{entry['kind']}，{entry['pages']} 页，入库 {entry['questions']} 题，"
                     f"耗时 {int(time.time() - started)} 秒，问题 {len(entry['issues'])}")
        summary = rebuild(source, output, job)
        report_path.write_text(json.dumps({
            "generated_at": dt.datetime.now().isoformat(timespec="seconds"),
            "pending": len(pending),
            "papers": report,
            "library": summary,
        }, ensure_ascii=False, indent=2), encoding="utf-8")
        if not pending:
            log(job, "本轮没有待处理试卷，已重建试卷库")
        if not within_deadline(hour):
            log(job, "到达截止时间，夜间拆卷结束")
            break
        time.sleep(max(args.interval, 1) * 60)


if __name__ == "__main__":
    sys.exit(main())
