#!/usr/bin/env python3
"""把教辅扫描件末段的【听力答案】【笔试答案】按卷切出来，挂到对应试卷的题目上。

答案页是 4 栏拼版，OCR 之后每页是一段连续文本，卷名前没有固定标记，
所以按“卷名行”切块，再用卷名里的 Unit 编号 / A、B 卷 / 专项序号做键，
与拆题时识别出的卷名对号。对不上的卷不挂，宁缺毋滥。

挂上去的参考答案只做展示（reference 字段），不改 answer、不降 needs_review，
避免把 OCR 噪声当官方答案参与自动判分。
"""

import re

ANSWER_MARK = re.compile(r"[【\[].{0,3}答案[】\]]")
MATERIAL_MARK = re.compile(r"[【\[]\s*听力材料\s*[】\]]")
TITLE_HINT = re.compile(r"Unit|单元|期中|期末|专项|易错|项目实践|梳理卷|统考")
AB = re.compile(r"[（(]\s*([AB])\s*卷")


def _norm(title):
    return re.sub(r"\s+", "", title).replace("(", "（").replace(")", "）")


def paper_key(title):
    s = _norm(title)
    ab = AB.search(s)
    m = re.search(r"(?:Unit|单元)(\d)", s, re.I)
    if m and ab:
        return f"U{m.group(1)}{ab.group(1)}"
    if "期中" in s and ab:
        return f"MID{ab.group(1)}"
    m = re.search(r"专项[^（]*（([一二三四五六七])）", s)
    if m:
        return f"Z{m.group(1)}"
    m = re.search(r"期末真题优化卷?（([一二三四五六七八九十]+)）", s)
    if m:
        return f"QP{m.group(1)}"
    m = re.search(r"期末趋势创新卷?（([一二三四五六七八九十]+)）", s)
    if m:
        return f"QT{m.group(1)}"
    if "易错重难" in s:
        return "YC"
    if "项目实践" in s:
        return "XM"
    if "期末统考" in s:
        return "QE"
    return ""


def is_title(line):
    line = line.strip()
    if not line or len(line) > 30 or len(line) < 3:
        return False
    if "【" in line or "[" in line or "听录音" in line or "答案" in line:
        return False
    if AB.search(line):
        return True
    if any(mark in line for mark in "，。、；：：“”\""):
        return False
    if TITLE_HINT.search(line) and ("卷" in line or "Unit" in line or "单元" in line):
        return True
    return False


def blocks(page_texts):
    """返回 [(title, lines)]：题干区之后的答案/听力材料按卷切块。"""
    start = None
    for index, (_, text) in enumerate(page_texts):
        if ANSWER_MARK.search(text) or MATERIAL_MARK.search(text):
            start = index
            break
    if start is None:
        return []
    out, current = [], None
    for _, text in page_texts[start:]:
        for raw in text.splitlines():
            line = raw.strip()
            if not line:
                continue
            if is_title(line):
                current = [line, []]
                out.append(current)
                continue
            if current is not None:
                current[1].append(line)
    return out


def reference_of(lines):
    """只取【…答案】之后的部分，跳过听力材料和解析。

    专项卷（二）起的答案块没有【笔试答案】标题，整块就是答案，直接返回。
    """
    for index, line in enumerate(lines):
        if ANSWER_MARK.search(line):
            return "\n".join(lines[index:]).strip()
    body = "\n".join(lines)
    if MATERIAL_MARK.search(body) or "听录音" in body:
        return ""
    return body.strip()


def attach(rows, page_texts):
    """给 rows 里每条题挂 paper_reference；返回匹配到参考答案的卷数。"""
    chunks = blocks(page_texts)
    if not chunks:
        return 0
    keyed = []
    for title, lines in chunks:
        ref = reference_of(lines)
        if ref:
            keyed.append((paper_key(title), title, ref))
    by_key = {}
    for key, _, ref in keyed:
        if key and key not in by_key:
            by_key[key] = ref

    papers = []
    for row in rows:
        name = row.get("paper") or ""
        if name not in papers:
            papers.append(name)

    # 卷名 OCR 花掉、算不出键的块，用相邻已知卷定位，只认唯一候选
    loose = [(i, title, ref) for i, (key, title, ref) in enumerate(keyed) if not key]
    for index, _, ref in loose:
        prev_key = next((k for k, _, _ in reversed(keyed[:index]) if k), "")
        next_key = next((k for k, _, _ in keyed[index + 1:] if k), "")
        lo = papers.index(next((p for p in papers if paper_key(p) == prev_key), papers[0])) if prev_key else -1
        hi = papers.index(next(p for p in papers if paper_key(p) == next_key)) if next_key else len(papers)
        candidates = [p for p in papers[lo + 1:hi] if p and paper_key(p) not in by_key]
        if len(candidates) == 1:
            by_key[paper_key(candidates[0])] = ref
            keyed[index] = (paper_key(candidates[0]), keyed[index][1], ref)

    hit = 0
    for name in papers:
        ref = by_key.get(paper_key(name))
        if not ref:
            continue
        hit += 1
        for row in rows:
            if (row.get("paper") or "") == name:
                row["paper_reference"] = ref
    return hit

def verify_groups(rows):
    """Auto-grade complete, explicitly numbered written single-choice groups."""
    groups = {}
    for row in rows:
        group = (row.get("paper"), row.get("section"))
        groups.setdefault(group, []).append(row)
    approved = 0
    for (_, section), items in groups.items():
        heading = re.fullmatch(r"([一二三四五六七八九十]+)[、.\s]*单项选择。?[（(](\d+)分[）)]", section or "")
        pending = [row for row in items if row.get("needs_review")]
        if not pending:
            continue
        for row in pending:
            row["review_reason"] = ("题型或大题编号无法可靠识别" if not heading else
                                    "整组题号、题干、选项或参考答案未通过校验")
        if not heading:
            continue
        references = {row.get("paper_reference") for row in items}
        if len(references) != 1 or None in references:
            continue
        reference = references.pop()
        _, marker, written = reference.partition("【笔试答案】")
        if not marker:
            continue
        number = heading[1]
        pattern = rf"(?m)^{number}[、.\s]*(\d+\s*[.．]\s*[A-D](?:\s*\d+\s*[.．]\s*[A-D])*)"
        matches = re.findall(pattern, written)
        keys = re.findall(r"(\d+)\s*[.．]\s*([A-D])", matches[0]) if len(matches) == 1 else []
        expected = list(range(1, int(heading[2]) + 1))
        if [int(key) for key, _ in keys] != expected:
            continue
        if sorted(row["q_no"] for row in items) != expected:
            continue
        answers = {int(key): value for key, value in keys}
        # A missing OCR blank, incomplete options or a corrected key blocks the group.
        if any(
            row.get("q_type") != "choice"
            or "____" not in row["stem"]
            or not re.fullmatch(r"ABC[D]?", "".join(option["key"] for option in row["options"]))
            or not all(option["text"].strip() for option in row["options"])
            or answers[row["q_no"]] not in {option["key"] for option in row["options"]}
            or (not row.get("needs_review") and row.get("answer") != answers[row["q_no"]])
            for row in items
        ):
            continue
        for row in pending:
            row.pop("review_reason", None)
            row.update(answer=answers[row["q_no"]], needs_review=False,
                       answer_evidence=f"笔试答案第{number}大题")
        approved += len(pending)
    return approved
