"""RAZ text/title cleanup shared by local importer."""
import re

BOILERPLATE_PREFIX = (
    "leveled book", "www.", "visit www", "written by", "illustrated by", "translated by",
    "©", "copyright", "all rights reserved", "learning a–z", "learning a-z",
    "readinga-z", "photo credits", "image credits", "图片来源", "图片版权",
    "table of contents", "glossary", "index", "words to know", "focus question",
    "discussion questions", "quiz", "answer key",
)
BOILERPLATE_SUFFIX = re.compile(r"[•·]\s*level\s+[a-z]{1,2}$", re.I)


def clean_lines(text: str) -> list[str]:
    """去掉封面/页眉页脚噪声；遇到版权/图片来源标记即截断该页。"""
    out: list[str] = []
    for raw in text.splitlines():
        ln = re.sub(r"\s+", " ", raw).strip()
        if not ln:
            continue
        low = ln.lower()
        if low.startswith(("photo credits", "image credits", "图片来源", "图片版权", "©")):
            break
        if any(low.startswith(p) for p in BOILERPLATE_PREFIX):
            continue
        if BOILERPLATE_SUFFIX.search(ln):
            continue
        if re.fullmatch(r"\d{1,3}", ln):
            continue
        if len(ln) <= 1:
            continue
        out.append(ln)
    return out


def clean_text(text: str) -> str:
    return "\n".join(clean_lines(text))


def normalize_title(t: str) -> str:
    """清掉文件名残留的空括号、尾部符号；全小写标题转首字母大写。"""
    t = re.sub(r"[（(【\[]\s*[)）】\]]", "", t)
    t = re.sub(r"\s*[（(【\[]\s*$", "", t)
    t = re.sub(r"\s*[•·]\s*", " ", t)
    t = re.sub(r"\s{2,}", " ", t).strip(" -_.·")
    if t.islower():
        t = " ".join(w[:1].upper() + w[1:] for w in t.split())
    return t


def pick_title(page_text: str, fallback: str) -> str:
    """从封面挑书名：跳过分级标识/作者/网址后取最长的一行，过短则与下一行拼接。"""
    lines = clean_lines(page_text)
    if not lines:
        return fallback
    cands = [ln for ln in lines[:8] if 2 <= len(ln) <= 70]
    if not cands:
        return fallback
    best = max(cands, key=len)
    idx = lines.index(best)
    if len(best.split()) <= 2 and idx + 1 < len(lines):
        nxt = lines[idx + 1]
        if nxt[:1].islower() or nxt.lower().startswith(("of ", "in ", "and ", "the ")):
            merged = f"{best} {nxt}".strip()
            if len(merged) <= 70:
                return merged
    return best


