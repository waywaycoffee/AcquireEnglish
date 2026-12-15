"""Parse supported sections of the IELTS Academic Reading sample booklet."""

import re

HEADING = "Academic Reading Sample Task"
RANGE = re.compile(r"Questions? (\d+)\s*[–-]\s*(\d+)")
NUMBER = re.compile(r"(?m)^(\d+)\n")
LETTER = re.compile(r"(?m)^([A-G])\n")
PAGE_NOISE = re.compile(r"(?m)^(?:Page \d+ of \d+|IELTS\.org)$")


def blocks(text, pattern):
    parts = pattern.split(text)
    keys = parts[1::2]
    if len(set(keys)) != len(keys):
        return {}
    return dict(zip(keys, (part.strip() for part in parts[2::2])))


def split_booklet(document):
    content = []
    for page in document:
        lines = (line.strip() for line in page.get_text().splitlines())
        content.append(PAGE_NOISE.sub("", "\n".join(line for line in lines if line)).strip())
    if not content or "IELTS Academic Reading Sample Tasks" not in " ".join(content[0].split()):
        return [], []

    questions, issues, start = [], [], 1
    for end, answer_page in enumerate(content):
        if not answer_page.startswith(HEADING) or "(Answers)" not in answer_page:
            continue
        title, answers = answer_page.split("(Answers)", 1)
        title = " ".join(title.split())
        pages = content[start:end]
        start = end + 1
        first = next((i for i, page in enumerate(pages) if page.startswith(HEADING)), None)
        if first is not None:
            pages = pages[first:]
        if title.endswith("True/False/Not Given"):
            kind = "true_false"
        elif title.endswith("Multiple Choice: one answer"):
            kind = "single_choice"
        elif title.endswith("Matching Sentence Endings"):
            kind = "matching"
        else:
            issues.append(f"第 {end + 1} 页答案对应的题组待解析：{title}")
            continue
        items = parse_section(pages, answers, kind, title, end)
        if items:
            questions.extend(items)
        else:
            issues.append(f"第 {end + 1} 页答案未能与题目完整匹配：{title}")
    return questions, issues


def parse_section(pages, answers, kind, title, answer_index):
    if len(pages) < 2 or not (number_range := RANGE.search(pages[-1])):
        return []
    numbers = [str(n) for n in range(int(number_range[1]), int(number_range[2]) + 1)]
    items = blocks(pages[-1], NUMBER)
    keys = blocks(answers, NUMBER)
    if list(items) != numbers or list(keys) != numbers:
        return []
    common_options = {}
    if kind == "true_false":
        common_options = {key: key for key in ("TRUE", "FALSE", "NOT GIVEN")}
    elif kind == "matching":
        last = numbers[-1]
        common_options = blocks(items[last], LETTER)
        if list(common_options) != list("ABCDEF"):
            return []
        items[last] = LETTER.split(items[last], maxsplit=1)[0].strip()
    result = []
    for number in numbers:
        question = items[number]
        options = common_options
        if kind == "single_choice":
            options = blocks(question, LETTER)
            question = LETTER.split(question, maxsplit=1)[0].strip()
            if list(options) != list("ABCD"):
                return []
        answer = keys[number].split("■", 1)[0].strip()
        if not question or answer not in options or not all(options.values()):
            return []
        result.append({
            "q_no": int(number), "stem": question, "answer": answer,
            "options": [{"key": key, "text": value} for key, value in options.items()],
            "passage": "\n".join(pages[:-1]), "stem_group": f"ielts-{answer_index + 1}",
            "q_type": "reading", "task_type": kind, "exam": "IELTS",
            "section": title, "question_page": answer_index, "answer_page": answer_index + 1,
        })
    return result
