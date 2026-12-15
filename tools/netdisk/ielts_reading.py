"""Parse the IELTS Academic Reading sample booklet into structured questions.

Supported task types: True/False/Not Given, single-answer multiple choice,
matching sentence endings, matching features, matching headings, and the
completion family (table, flow-chart, note, sentence, summary, diagram label).
Completion answers are free text, so they are kept as reference answers and
marked needs_review: they can be answered but are never auto-graded.
Multi-answer multiple choice ("choose TWO letters") stays out of the bank until
someone models its two-letter answers.
"""

import re

HEADING = "Academic Reading Sample Task"
NUMBER = re.compile(r"(?m)^(\d{1,2})\n")
LETTER = re.compile(r"(?m)^([A-G])\n")
PAGE_NOISE = re.compile(r"(?m)^(?:Page \d+ of \d+|IELTS\.org)$")
BLANK = r"(?:…+|\.{3,}|_{3,}|⋯+)"
INLINE_BLANK = re.compile(rf"(?m)([^\n]{{0,150}}?)(?<!\d)(\d{{1,2}})\s*{BLANK}([^\n]{{0,90}})")
STANDALONE_BLANK = re.compile(rf"(?m)^(\d{{1,2}})\s*{BLANK}")
ROMAN = re.compile(r"(?:i{1,3}|iv|v|vi{1,3}|ix|x)")


def blocks(text, pattern):
    parts = pattern.split(text)
    keys = parts[1::2]
    if len(set(keys)) != len(keys):
        return {}
    return dict(zip(keys, (part.strip() for part in parts[2::2])))


def page_texts(document):
    pages = []
    for page in document:
        lines = (line.strip() for line in page.get_text().splitlines())
        pages.append(PAGE_NOISE.sub("", "\n".join(line for line in lines if line)).strip())
    return pages


def answer_keys(answer_text):
    """按答案页逐行解析出 {题号: [答案行]}。"""
    tokens = [line.strip() for line in answer_text.splitlines() if line.strip()]
    keys, index = {}, 0
    while index < len(tokens):
        match = re.fullmatch(r"(\d{1,2})", tokens[index])
        if not match:
            index += 1
            continue
        number = int(match.group(1))
        index += 1
        values = []
        while index < len(tokens):
            token = tokens[index]
            if re.fullmatch(r"\d{1,2}", token) or token.startswith("Alternative answers"):
                break
            values.append(token)
            index += 1
        keys[number] = values
    return keys


def split_booklet(document):
    content = page_texts(document)
    if not content or "IELTS Academic Reading Sample Tasks" not in " ".join(content[0].split()):
        return [], []

    questions, issues = [], []
    start = 1
    for end, answer_page in enumerate(content):
        if not answer_page.startswith(HEADING) or "(Answers)" not in answer_page:
            continue
        title, answers = answer_page.split("(Answers)", 1)
        title = " ".join(title.split())
        task_pages = content[start:end]
        start = end + 1

        handler = pick_handler(title)
        if handler is None:
            issues.append(f"第 {end + 1} 页答案对应的题组待解析：{title}")
            continue
        items, error = handler(task_pages, answers, title, end)
        questions.extend(items)
        if error:
            issues.append(f"第 {end + 1} 页答案对应的题组待解析：{title}（{error}）")
    return questions, issues


def pick_handler(title):
    name = title.lower()
    if "more than one answer" in name:
        return multi_answer
    if name.endswith("matching features"):
        return matching_features
    if name.endswith("matching headings"):
        return matching_headings
    if name.endswith("true/false/not given"):
        return true_false
    if name.endswith("one answer"):
        return single_choice
    if name.endswith("matching sentence endings"):
        return matching_endings
    if "completion" in name:
        return completion
    return None


def find_block_page(pages, numbers):
    for page in reversed(pages):
        found = blocks(page, NUMBER)
        if found and set(str(number) for number in numbers) <= set(found):
            return page, found
    return None, {}


def slug(title):
    return re.sub(r"[^a-z]+", "-", title.lower().replace("academic reading sample task", "")).strip("-")


def base_row(number, stem, options, answer, title, index, pages):
    return {
        "q_no": number,
        "stem": stem,
        "answer": answer,
        "options": [{"key": key, "text": value} for key, value in options.items()],
        "passage": "\n".join(pages),
        "stem_group": f"ielts-{index + 1}",
        "q_type": "reading",
        "task_type": slug(title),
        "exam": "IELTS",
        "section": title,
        "answer_page": index + 1,
    }


def first_answer(keys, number):
    values = keys.get(number) or [""]
    return values[0].split("■")[0].strip()


def true_false(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    page, found = find_block_page(pages, numbers)
    if page is None:
        return [], "题号页未找到"
    options = {key: key for key in ("TRUE", "FALSE", "NOT GIVEN")}
    rows = []
    for number in numbers:
        answer, stem = first_answer(keys, number), found[str(number)].strip()
        if not stem or answer not in options:
            return [], "题干或答案不完整"
        rows.append(base_row(number, stem, options, answer, title, index, pages))
    return rows, None


def single_choice(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    page, found = find_block_page(pages, numbers)
    if page is None:
        return [], "题号页未找到"
    rows = []
    for number in numbers:
        block = found[str(number)]
        options = blocks(block, LETTER)
        stem = LETTER.split(block, maxsplit=1)[0].strip()
        answer = first_answer(keys, number)
        if list(options) != list("ABCD") or answer not in options or not stem:
            return [], "选项或答案不完整"
        rows.append(base_row(number, stem, options, answer, title, index, pages))
    return rows, None


def matching_endings(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    page, found = find_block_page(pages, numbers)
    if page is None:
        return [], "题号页未找到"
    last = str(numbers[-1])
    options = blocks(found[last], LETTER)
    if list(options) != list("ABCDEF"):
        return [], "句尾选项不完整"
    found = dict(found)
    found[last] = LETTER.split(found[last], maxsplit=1)[0].strip()
    rows = []
    for number in numbers:
        answer, stem = first_answer(keys, number), found[str(number)].strip()
        if answer not in options or not stem:
            return [], "题干或答案不完整"
        rows.append(base_row(number, stem, options, answer, title, index, pages))
    return rows, None


def option_list(tail):
    """解析「A / 选项文本」或「A B C 后接三行文本」两种课程表。"""
    lines = [item.strip() for item in tail.splitlines() if item.strip()]
    letters = [line for line in lines if re.fullmatch(r"[A-H]", line)]
    if letters and lines[: len(letters)] == letters:
        texts = lines[len(letters):]
        if len(texts) >= len(letters):
            return dict(zip(letters, texts[: len(letters)]))
    options, current = {}, None
    for line in lines:
        if re.fullmatch(r"[A-H]", line):
            current = line
            options[current] = ""
        elif current:
            options[current] = f"{options[current]} {line}".strip()
    return options


def matching_features(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    page, found = find_block_page(pages, numbers)
    if page is None:
        return [], "题号页未找到"
    last = str(numbers[-1])
    block = found[last]
    marker = "First invented or used by"
    if marker not in block:
        return [], "选项列表未解析"
    options = option_list(block.split(marker, 1)[1])
    found = dict(found)
    found[last] = block.split(marker, 1)[0].strip()
    if not options or not all(options.values()):
        return [], "选项文本不完整"
    rows = []
    for number in numbers:
        answer, stem = first_answer(keys, number), found[str(number)].strip()
        if answer not in options or not stem:
            return [], "题干或答案不完整"
        rows.append(base_row(number, stem, options, answer, title, index, pages))
    return rows, None


def heading_options(page):
    if "List of Headings" not in page:
        return {}
    lines = [line.strip() for line in page.split("List of Headings", 1)[1].splitlines() if line.strip()]
    options, current = {}, None
    for line in lines:
        if ROMAN.fullmatch(line) and len(line) <= 4:
            current = line
            options[current] = ""
        elif current:
            if options[current]:
                break
            options[current] = line
    return options


def matching_headings(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    page, found = find_block_page(pages, numbers)
    if page is None:
        return [], "题号页未找到"
    options = heading_options(page)
    if len(options) < 4 or not all(options.values()):
        return [], "标题列表未解析"
    rows = []
    for number in numbers:
        answer = (keys.get(number) or [""])[0].split()[0].strip()
        block = re.sub(r"(?m)^Example$", "", found[str(number)])
        parts = [part.strip() for part in block.split("\n") if part.strip()]
        stem = parts[0] if parts else ""
        if answer not in options or not stem:
            return [], "题干或答案不完整"
        rows.append(base_row(number, stem, options, answer, title, index, pages))
    return rows, None


def multi_answer(pages, answers, title, index):
    """「选择两项」题组：给出全部选项和官方两项答案，只作参考不计分。"""
    text = "\n".join(pages)
    options_by_number = multi_options(text)
    if not options_by_number:
        return [], "选项列表未解析"
    groups = multi_groups(answers)
    if not groups:
        return [], "答案分组未解析"
    rows = []
    for key, letters in groups.items():
        prompt = multi_prompt(text, key)
        if not prompt:
            return [], f"{key} 题题干未解析"
        first = int(re.match(r"\d+", key).group(0))
        options = options_by_number.get(str(first))
        if not options:
            return [], f"{key} 题选项未解析"
        rows.append({
            "q_no": first,
            "stem": f"{prompt}（第 {key} 题，选两项）",
            "answer": "",
            "reference": "、".join(letters) + "（顺序不限）",
            "options": [{"key": k, "text": v} for k, v in options.items()],
            "passage": text,
            "stem_group": f"ielts-{index + 1}",
            "q_type": "reading",
            "task_type": slug(title),
            "exam": "IELTS",
            "section": title,
            "answer_page": index + 1,
            "needs_review": True,
        })
    return rows, None


def multi_options(text):
    """按「Questions N and M」分段，各自解析 A-G 选项。"""
    segments = re.split(r"(?m)^Questions? (\d+) and (\d+)\s*$", text)
    options_by_number = {}
    for i in range(1, len(segments), 3):
        first = segments[i]
        body = segments[i + 2]
        options = option_list(body)
        if len(options) >= 5 and all(options.values()):
            options_by_number[first] = options
    return options_by_number


def multi_groups(answers):
    tokens = [line.strip() for line in answers.splitlines() if line.strip()]
    groups, current = {}, None
    for token in tokens:
        match = re.fullmatch(r"(\d+)\s*[&和]\s*(\d+)", token)
        if match:
            current = f"{match.group(1)}&{match.group(2)}"
            groups[current] = []
            continue
        if current and re.match(r"[A-G]\b", token):
            groups[current].append(token.split("■")[0].strip())
    return {key: value for key, value in groups.items() if value}


def multi_prompt(text, key):
    first = re.match(r"\d+", key).group(0)
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    start = next((i for i, line in enumerate(lines) if line.startswith(f"Questions {first}")), None)
    if start is None:
        return ""
    for line in lines[start:start + 8]:
        if re.match(r"^(Which|What|Who|Where|When|Why|How)\b", line):
            return line
    return ""


def completion(pages, answers, title, index):
    keys = answer_keys(answers)
    numbers = sorted(keys)
    text = "\n".join(pages)
    stems = block_stems(pages, numbers)
    rows = []
    for number in numbers:
        values = keys.get(number) or []
        if not values:
            return [], "答案为空"
        reference = " 或 ".join(
            part.strip() for part in re.split(r"[■/]", " ".join(values)) if part.strip()
        )
        stem = stems.get(number) or blank_stem(text, number) or f"第 {number} 空（{title}）"
        rows.append({
            "q_no": number,
            "stem": stem,
            "answer": "",
            "reference": reference,
            "options": [],
            "passage": text,
            "stem_group": f"ielts-{index + 1}",
            "q_type": "reading",
            "task_type": slug(title),
            "exam": "IELTS",
            "section": title,
            "answer_page": index + 1,
            "needs_review": True,
        })
    return rows, None


def block_stems(pages, numbers):
    """题号单独成行时，直接取题号后的整句作为题干。"""
    wanted = {str(number) for number in numbers}
    for page in pages:
        found = blocks(page, NUMBER)
        if found and wanted <= set(found):
            stems = {}
            for number in numbers:
                text = tidy_stem(found[str(number)])
                if re.search(r"[A-Za-z]{2}", text):
                    stems[number] = text
            if stems:
                return stems
    return {}


def tidy_stem(text):
    text = text.replace("⁄", "/")
    text = re.sub(rf"(?m)^\s*{BLANK}\s*$", "______", text)
    text = re.sub(BLANK, "______", text)
    text = re.sub(r"______+", "______", text)
    text = " ".join(text.split())
    return text.strip(" .")


def blank_stem(text, number):
    for match in INLINE_BLANK.finditer(text):
        if int(match.group(2)) != number:
            continue
        left = " ".join(match.group(1).split())[-110:]
        right = " ".join(match.group(3).split())[:80]
        stem = re.sub(r"^(?:•|\d+\s*)", "", f"{left} ______ {right}".strip()).strip()
        if re.search(r"[A-Za-z\u4e00-\u9fff]{2}", stem):
            return tidy_stem(stem)
    for match in STANDALONE_BLANK.finditer(text):
        if int(match.group(1)) != number:
            continue
        previous = [line.strip() for line in text[: match.start()].splitlines() if line.strip()]
        context = " ".join(previous[-2:])
        context = re.sub(rf"\b\d{{1,2}}\s*{BLANK}", "", context)
        context = context[-90:]
        if re.search(r"[A-Za-z\u4e00-\u9fff]{2}", context):
            return f"{tidy_stem(context)} ______".strip()
    return ""
