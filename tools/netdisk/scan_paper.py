#!/usr/bin/env python3
"""把扫描试卷的 OCR 文本整理成题库行。

只保留带 A/B/C 选项的客观题；听力题因缺少音频跳过，填空、判断、排序、
连线等题型仍留在原卷里，由人工按答题页处理。这些题没有官方答案，一律标记
needs_review，只作离线练习，不参与自动判分和随机抽题。
"""

import re

OPTION = re.compile(r"(?<![A-Za-z])([A-D])\s*[.、．]\s*")
ITEM = re.compile(r"^[（(]?\s*[）)]?\s*(\d{1,2})\s*[.、．]\s*(.*)$")
SECTION = re.compile(r"[（(][^）)]{0,20}分[）)]\s*$")
LISTENING = re.compile(r"听录音|听力|所听内容")
NOISE = re.compile(r"根据|选择|任务|思维导图|给下列|填一填|读一读|（|）")


def extract(page_texts):
    rows, issues = [], []
    section = ""
    listening = False
    item = None
    skipped = 0

    def close():
        nonlocal item, skipped
        if not item:
            return
        question = build(item, section)
        if question is None:
            if len(item["parts"]) > 1:
                skipped += 1
        else:
            rows.append(question)
        item = None

    for page, text in page_texts:
        for raw in text.splitlines():
            line = raw.strip()
            if not line:
                continue
            if SECTION.search(line) or line.startswith(("听力部分", "笔试部分")):
                close()
                section = line
                listening = bool(LISTENING.search(line))
                continue
            match = ITEM.match(line)
            if match:
                close()
                if listening:
                    continue
                item = {"q_no": int(match.group(1)), "parts": [match.group(2)], "section": section, "page": page}
                continue
            if item is None or listening:
                continue
            if OPTION.search(line) or item["parts"]:
                item["parts"].append(line)
    close()
    if skipped:
        issues.append(f"{skipped} 道题的选项未能完整识别，已跳过")
    return rows, issues


def clean(value):
    value = re.sub(r"[（(]\s*$", "", value.strip())
    value = re.sub(r"^[）)]\s*", "", value)
    return value.strip(" ，,。;；:：")


def build(item, section):
    parts = [clean(part) for part in item["parts"]]
    text = " ".join(part for part in parts if part).strip()
    if not text:
        return None
    marks = list(OPTION.finditer(text))
    if len(marks) < 2 or [mark.group(1) for mark in marks] != [chr(65 + i) for i in range(len(marks))]:
        return None
    stem = text[: marks[0].start()].strip(" ，,。;；")
    options = []
    for index, mark in enumerate(marks):
        end = marks[index + 1].start() if index + 1 < len(marks) else len(text)
        value = text[mark.end():end].strip(" ，,。;；")
        if not value or len(value) > 40 or NOISE.search(value):
            return None
        options.append({"key": mark.group(1), "text": value})
    if not stem:
        stem = section or "选择正确答案"
    if len(stem) < 4 or len(stem) > 160:
        return None
    if "分）" in stem or "听力" in stem or "听录音" in stem:
        return None
    return {
        "q_no": item["q_no"],
        "stem": stem,
        "options": options,
        "answer": "",
        "needs_review": True,
        "section": section,
        "source_page": item["page"],
        "q_type": "choice",
    }
