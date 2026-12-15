#!/usr/bin/env python3
"""把扫描试卷的 OCR 文本整理成题库行。

只保留带 A/B/C 选项的客观题；听力题因缺少音频跳过，填空、判断、排序、
连线等题型仍留在原卷里，由人工按答题页处理。这些题没有官方答案，一律标记
needs_review，只作离线练习，不参与自动判分和随机抽题。

整本教辅（多份单元卷合订）按“考试时间：xx 分钟”切分成多份试卷，每行题目
带上所属卷名，答题页据此分节。
"""

import re

OPTION = re.compile(r"(?<![A-Za-z])([A-D])\s*[.、．]\s*")
ITEM = re.compile(r"^[（(]?\s*[）)]?\s*(\d{1,2})\s*[.、．]\s*(.*)$")
SECTION = re.compile(r"[（(][^）)]{0,20}分[）)]\s*$")
LISTENING = re.compile(r"听录音|听力|所听内容|听两遍")
NOISE = re.compile(r"根据|选择|任务|思维导图|给下列|填一填|读一读|（|）")
SCORE = re.compile(r"[（(][^（）()]{0,14}分[）)]")
DURATION = re.compile(r"(?:考试)?时间[：:]\s*\d+\s*分钟")
PAPER_TITLE = re.compile(r"(Unit|单元|期中|期末|专项|阶段|真题|模拟)", re.I)
HEADING = re.compile(r"专项突破提优卷")
PAIR = re.compile(r"[（(]\s*([A-Za-z][A-Za-z'’ -]{1,18})\s*/\s*([A-Za-z][A-Za-z'’ -]{1,18})\s*[）)]")
SECTION_LABEL = re.compile(r"^(核心素养巩固|关键能力提优|同步单元\s*分层提优|素养巩固)$")


def normalize(text):
    value = text.strip(" ・•·.。()（）［］【】|")
    value = re.sub(r"^[^A-Za-z\u4e00-\u9fff0-9]+", "", value)
    value = re.sub(r"^(?:L|I|1|［|【)?\s*[nm]it", "Unit", value, flags=re.I)
    value = re.sub(r"^[\[［【]?\s*init", "Unit", value, flags=re.I)
    value = re.sub(r"^Unit\s*\+", "Unit 4", value, flags=re.I)
    value = re.sub(r"^(Unit)\s*(\d)", r"\1 \2", value, flags=re.I)
    value = re.sub(r"期\s*[未末]", "期末", value)
    value = re.sub(r"趙势", "趋势", value)
    value = value.strip(" ・•·.。()（）［］【】|")
    if "（" in value and "）" not in value:
        value += "）"
    return value


def paper_title(candidates, index):
    """从“考试时间”前面的几行里挑卷名，挑不到就用序号兜底。"""
    for line in reversed(candidates):
        value = normalize(line)
        if not 4 <= len(value) <= 24:
            continue
        if SECTION_LABEL.match(value):
            continue
        if not PAPER_TITLE.search(value):
            continue
        return value
    return f"第 {index} 卷"


def extract(page_texts):
    rows, issues = [], []
    section = ""
    listening = False
    item = None
    skipped = 0
    paper_no = 0
    paper = ""
    recent = []
    started = False

    def close():
        nonlocal item, skipped
        if not item:
            return
        item["paper"] = paper
        question = build(item, section)
        if question is None:
            if len(item["parts"]) > 1:
                skipped += 1
        else:
            rows.append(question)
        item = None

    def new_paper(title):
        nonlocal paper_no, paper
        close()
        paper_no += 1
        paper = title or f"第 {paper_no} 卷"

    for page, text in page_texts:
        for raw in text.splitlines():
            line = raw.strip()
            if not line:
                continue
            if DURATION.search(line):
                started = True
                new_paper(paper_title(recent, paper_no + 1))
                recent = []
                continue
            if started and HEADING.search(line):
                title = normalize(line)
                if title != paper:
                    new_paper(title)
                recent = []
                continue
            recent = (recent + [line])[-4:]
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
        return build_pair(item, text, section)
    stem = text[: marks[0].start()].strip(" ，,。;；")
    options = []
    for index, mark in enumerate(marks):
        end = marks[index + 1].start() if index + 1 < len(marks) else len(text)
        value = text[mark.end():end].strip(" ，,。;；")
        if not value or len(value) > 40 or NOISE.search(value):
            return None
        options.append({"key": mark.group(1), "text": value})
    if not stem:
        # 题干为空时用大题要求兜底：只认“选出/单项选择/发音”这类指令，
        # “（听两遍，5分）”“（每空一词，6分）”这种只有分值的分节说明直接跳过。
        stem = SCORE.sub("", section).strip(" ，,。;；")
        if not re.search(r"选出|单项选择|不同类|同类|发音", stem):
            return None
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
        "paper": item.get("paper", ""),
        "source_page": item["page"],
        "q_type": "choice",
    }


def build_pair(item, text, section):
    """括号里给两个词让选的填空题（如“（sweep/cook）”）转成两选项题。"""
    if OPTION.search(text):
        return None
    pairs = list(PAIR.finditer(text))
    if len(pairs) != 1:
        return None
    left, right = (value.strip() for value in pairs[0].groups())
    if not left or not right or left.lower() == right.lower():
        return None
    stem = f"{text[:pairs[0].start()]} ____ {text[pairs[0].end():]}".strip()
    stem = re.sub(r"\s+", " ", stem).strip(" ，,。;；")
    if not 8 <= len(stem) <= 120:
        return None
    if "/" in stem or stem.count("（") != stem.count("）") or stem.count("(") != stem.count(")"):
        return None
    if re.search(r"[.。！？]\s*____", stem):
        return None
    if "分）" in stem or "听力" in stem or "听录音" in stem:
        return None
    return {
        "q_no": item["q_no"],
        "stem": stem,
        "options": [{"key": "A", "text": left}, {"key": "B", "text": right}],
        "answer": "",
        "needs_review": True,
        "section": section,
        "paper": item.get("paper", ""),
        "source_page": item["page"],
        "q_type": "choice_pair",
    }
