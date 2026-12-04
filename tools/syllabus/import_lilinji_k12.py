#!/usr/bin/env python3
"""Preload English Vocabulary Vault word books into the cloud syllabus.

Source: https://github.com/lilinji/English (CC BY-NC-SA 4.0)

Downloads vocab spreadsheets and text lists (xlsx / xls / txt / csv / tsv)
from the whole vault and writes one JSON per book into
``services/api/data/syllabus/``. Markdown, PDF, images, and docx notes are
skipped. A file that parses to 0 words is logged and skipped.

Book ids match the app: ``lilinji_`` + first 16 hex chars of SHA-1(github path).
A learner who already saved the same file from 开源词库 keeps that shelf entry.

``examTag`` is what the shelf uses (the catalog does not send the GitHub path):

- KET / PET / FCE / IELTS / TOEFL → 国际语言测评
- ``8.国际英语`` (Side by Side, 剑桥国际英语教程) and Think / Power Up /
  国家地理 titles → ORIGINAL (原版教材). Those named series are not in the
  vault today; the folder that is there is still an original-course shelf.
- Publisher textbooks stay PEP / JH / SH. 中考 → ZK. 高考 → GK.

Usage::

  python tools/syllabus/import_lilinji_k12.py
  python tools/syllabus/import_lilinji_k12.py --self-test
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import re
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "services" / "api" / "data" / "syllabus"
TREE_URL = "https://api.github.com/repos/lilinji/English/git/trees/main?recursive=1"
RAW_BASE = "https://raw.githubusercontent.com/lilinji/English/main"
PROXY_BASE = "https://ghproxy.net/https://raw.githubusercontent.com/lilinji/English/main"
UA = "AcquireEnglish-SyllabusImport/1.0"

# Same attribution string the app shows for on-demand vault downloads.
DISCLAIMER = (
    "社区开源词表（CC BY-NC-SA 4.0）。仅供个人学习，请勿商用再分发。"
)

VOCAB_EXTS = (".xlsx", ".xls", ".txt", ".csv", ".tsv")

_WORD_RE = re.compile(r"[^a-z0-9'\-\s]+")
_SPACE_RE = re.compile(r"\s+")
_HEADER_HINTS = ("单词", "word", "词汇", "音标", "phonetic", "释义")


def book_id(path: str) -> str:
    digest = hashlib.sha1(path.encode("utf-8")).hexdigest()[:16]
    return f"lilinji_{digest}"


def _token(hay: str, token: str) -> bool:
    return re.search(rf"(^|[^a-z]){re.escape(token)}([^a-z]|$)", hay) is not None


def _is_original_course(path: str, name: str, hay: str) -> bool:
    """ELT course series, not every file that happens to sit near them.

    Think / Power Up / 国家地理 are not in the vault. The original-course
    folder that does exist is ``8.国际英语`` (Side by Side + 剑桥国际英语教程).
    """
    if path.startswith("8.国际英语/"):
        return True
    if any(token in name for token in ("国家地理", "剑桥国际英语教程", "朗文国际英语教程")):
        return True
    if "national geographic" in hay or "power up" in hay or "side by side" in hay:
        return True
    return _token(hay, "think")


def exam_tag(path: str, name: str) -> str:
    """Tag the shelf can classify without the GitHub path."""
    hay = f"{path} {name}".lower()
    # International exams before grade words, so KET does not become 小学.
    if (
        path.startswith("7.雅思")
        or path.startswith("7.托福")
        or "雅思" in name
        or "托福" in name
        or _token(hay, "ielts")
        or _token(hay, "toefl")
        or _token(hay, "ket")
        or (_token(hay, "pet") and "pets" not in hay)
        or _token(hay, "fce")
    ):
        if path.startswith("7.雅思") or "雅思" in name or _token(hay, "ielts"):
            return "IELTS"
        if path.startswith("7.托福") or "托福" in name or _token(hay, "toefl"):
            return "TOEFL"
        if _token(hay, "ket"):
            return "KET"
        if _token(hay, "pet") and "pets" not in hay:
            return "PET"
        if _token(hay, "fce"):
            return "FCE"
        return "INTL-EXAM"
    if _is_original_course(path, name, hay):
        return "ORIGINAL"
    if path.startswith("2.中考") or "中考" in name:
        return "ZK"
    if path.startswith("2.高考") or "高考" in name:
        return "GK"
    if any(token in name for token in ("高中", "高一", "高二", "高三", "必修", "选修")):
        return "SH"
    # 七年级 before 三年级, so 「三年级起点七年级」 stays 初中.
    if any(token in name for token in ("初中", "七年级", "八年级", "九年级", "初一", "初二", "初三")):
        return "JH"
    if any(
        token in name
        for token in ("小学", "一年级", "二年级", "三年级", "四年级", "五年级", "六年级")
    ):
        return "PEP"
    if path.startswith("3.四级") or "四级" in name or "cet4" in hay or "cet-4" in hay:
        return "CET4"
    if path.startswith("4.六级") or "六级" in name or "cet6" in hay or "cet-6" in hay:
        return "CET6"
    if path.startswith("3.专四") or "专四" in name or "tem4" in hay or "tem-4" in hay:
        return "TEM4"
    if path.startswith("4.专八") or "专八" in name or "tem8" in hay or "tem-8" in hay:
        return "TEM8"
    if path.startswith("5.考研") or "考研" in name:
        return "KY"
    if path.startswith("6.考博") or "考博" in name:
        return "PHD"
    if path.startswith("6.研究生") or "研究生" in name:
        return "GRAD"
    if path.startswith("8.新概念") or "新概念" in name:
        if "青少" in name or "入门" in name:
            return "NCE-YLE"
        return "NCE"
    if path.startswith("8.商务") or "商务" in name or _token(hay, "bec"):
        return "BEC"
    if path.startswith("8.新世纪") or "英专" in name or "英语专业" in name:
        return "COLLEGE"
    if path.startswith("3.大学英语") or "大学" in name:
        return "COLLEGE"
    if "托业" in name or _token(hay, "toeic"):
        return "TOEIC"
    if _token(hay, "gre"):
        return "GRE"
    if _token(hay, "gmat"):
        return "GMAT"
    if _token(hay, "sat"):
        return "SAT"
    if _token(hay, "act"):
        return "ACT"
    if path.startswith("9.扇贝") or "程序员" in name:
        return "IT"
    if path.startswith("1."):
        return "K12"
    return "OTHER"


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def _column_index(cell_ref: str) -> int:
    letters = "".join(ch for ch in cell_ref if ch.isalpha())
    n = 0
    for ch in letters:
        n = n * 26 + (ord(ch.upper()) - 64)
    return n - 1


def _text_of(node: ET.Element) -> str:
    parts: list[str] = []
    for el in node.iter():
        if _local(el.tag) == "t" and el.text:
            parts.append(el.text)
    return "".join(parts)


def _shared_strings(zf: zipfile.ZipFile) -> list[str]:
    name = "xl/sharedStrings.xml"
    if name not in zf.namelist():
        return []
    root = ET.fromstring(zf.read(name))
    out: list[str] = []
    for child in root:
        if _local(child.tag) == "si":
            out.append(_text_of(child))
    return out


def _sheet_xml(zf: zipfile.ZipFile) -> bytes | None:
    names = [
        n
        for n in zf.namelist()
        if n.startswith("xl/worksheets/") and n.endswith(".xml")
    ]
    if not names:
        return None
    preferred = "xl/worksheets/sheet1.xml"
    chosen = preferred if preferred in names else sorted(names)[0]
    return zf.read(chosen)


def _cell_value(cell: ET.Element, shared: list[str]) -> str:
    kind = cell.attrib.get("t", "")
    value_node = None
    inline = None
    for child in list(cell):
        name = _local(child.tag)
        if name == "v":
            value_node = child
        elif name == "is":
            inline = child
    if kind == "inlineStr":
        return _text_of(inline if inline is not None else cell).strip()
    raw = "" if value_node is None or value_node.text is None else value_node.text
    if kind == "s":
        try:
            return shared[int(raw)]
        except (ValueError, IndexError):
            return ""
    return raw.strip()


def _looks_like_header(cells: dict[int, str]) -> bool:
    joined = " ".join(cells.values()).lower()
    return any(hint in joined for hint in _HEADER_HINTS)


def _normalize_lemma(raw: str) -> str:
    word = raw.strip().lower().replace("“", "'").replace("”", "'").replace("‘", "'").replace("’", "'")
    word = _WORD_RE.sub(" ", word)
    word = _SPACE_RE.sub(" ", word).strip()
    if not word or word.isdigit():
        return ""
    return word


def _gloss(raw: str) -> str:
    text = _SPACE_RE.sub(" ", raw.replace("\r", " ").replace("\n", " ")).strip()
    if len(text) > 240:
        text = text[:240].rstrip()
    return text


def parse_xlsx(data: bytes) -> list[dict[str, str]]:
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        sheet = _sheet_xml(zf)
        if sheet is None:
            return []
        shared = _shared_strings(zf)
        root = ET.fromstring(sheet)
    rows: list[dict[int, str]] = []
    for row in root.iter():
        if _local(row.tag) != "row":
            continue
        cells: dict[int, str] = {}
        for cell in list(row):
            if _local(cell.tag) != "c":
                continue
            ref = cell.attrib.get("r", "")
            if not ref:
                continue
            text = _cell_value(cell, shared).strip()
            if text:
                cells[_column_index(ref)] = text
        if cells:
            rows.append(cells)
    if not rows:
        return []

    header = rows[0]
    word_col = 0
    gloss_col = -1
    for key, value in header.items():
        h = value.lower()
        if any(token in h for token in ("单词", "word", "词汇", "lemma", "英文")):
            word_col = key
        elif any(token in h for token in ("释义", "中文", "意思", "definition", "meaning", "gloss", "翻译")):
            gloss_col = key
    if gloss_col < 0:
        cols = sorted(header)
        if len(cols) >= 4:
            gloss_col = cols[3]
        elif len(cols) >= 3:
            gloss_col = cols[2]
        elif len(cols) >= 2:
            gloss_col = cols[1]

    start = 1 if _looks_like_header(header) else 0
    seen: set[str] = set()
    words: list[dict[str, str]] = []
    for row in rows[start:]:
        lemma = _normalize_lemma(row.get(word_col, ""))
        if not lemma or lemma in seen:
            continue
        seen.add(lemma)
        item = {"word": lemma}
        gloss = _gloss(row.get(gloss_col, "")) if gloss_col >= 0 else ""
        if gloss:
            item["gloss"] = gloss
        words.append(item)
    return words


_POS_TOKEN = re.compile(
    r"^(?:n|vt|vi|v|adj|adv|prep|conj|pron|art|num|aux|modal|abbr|pl|a)\.?",
    re.IGNORECASE,
)
_EN_TOKEN = re.compile(r"^[A-Za-z][A-Za-z0-9'’\-]*$")


def _split_vocab_line(line: str) -> tuple[str, str]:
    """Shanbei-style ``word adj.中文`` or a delimited word/gloss row."""
    if "\t" in line:
        parts = [part.strip() for part in line.split("\t") if part.strip()]
        if not parts:
            return "", ""
        return parts[0], parts[-1] if len(parts) > 1 else ""
    parts = line.split()
    if not parts:
        return "", ""
    words: list[str] = []
    index = 0
    while index < len(parts):
        token = parts[index]
        if _POS_TOKEN.match(token) or re.search(r"[\u4e00-\u9fff]", token):
            break
        if not _EN_TOKEN.match(token):
            break
        words.append(token)
        index += 1
    if not words:
        return "", ""
    return " ".join(words), " ".join(parts[index:])


def parse_text(data: bytes) -> list[dict[str, str]]:
    raw = data.decode("utf-8-sig", errors="replace")
    if raw.count("\x00") > 2:
        return []
    lines = []
    for line in raw.splitlines():
        text = line.strip()
        if not text or text.startswith("#"):
            continue
        lines.append(text)
    if not lines:
        return []
    sample = lines[:30]
    if sum(1 for line in sample if "\t" in line) >= 3:
        rows = []
        for line in lines:
            cells = {
                index: part.strip()
                for index, part in enumerate(line.split("\t"))
                if part.strip()
            }
            if cells:
                rows.append(cells)
        return _words_from_rows(rows)
    header_cells = {
        index: part.strip()
        for index, part in enumerate(re.split(r"\s*,\s*", lines[0]))
        if part.strip()
    }
    if "," in lines[0] and _looks_like_header(header_cells):
        rows = []
        for line in lines:
            cells = {
                index: part.strip()
                for index, part in enumerate(re.split(r"\s*,\s*", line))
                if part.strip()
            }
            if cells:
                rows.append(cells)
        return _words_from_rows(rows)
    seen: set[str] = set()
    words: list[dict[str, str]] = []
    for line in lines:
        lemma_raw, gloss_raw = _split_vocab_line(line)
        lemma = _normalize_lemma(lemma_raw)
        if not lemma or lemma in seen:
            continue
        seen.add(lemma)
        item = {"word": lemma}
        gloss = _gloss(gloss_raw)
        if gloss:
            item["gloss"] = gloss
        words.append(item)
    return words


def _words_from_rows(rows: list[dict[int, str]]) -> list[dict[str, str]]:
    if not rows:
        return []
    header = rows[0]
    word_col = 0
    gloss_col = -1
    for key, value in header.items():
        h = value.lower()
        if any(token in h for token in ("单词", "word", "词汇", "lemma", "英文")):
            word_col = key
        elif any(token in h for token in ("释义", "中文", "意思", "definition", "meaning", "gloss", "翻译")):
            gloss_col = key
    if gloss_col < 0:
        cols = sorted(header)
        if len(cols) >= 4:
            gloss_col = cols[3]
        elif len(cols) >= 3:
            gloss_col = cols[2]
        elif len(cols) >= 2:
            gloss_col = cols[1]
    start = 1 if _looks_like_header(header) else 0
    seen: set[str] = set()
    words: list[dict[str, str]] = []
    for row in rows[start:]:
        lemma = _normalize_lemma(row.get(word_col, ""))
        if not lemma or lemma in seen:
            continue
        seen.add(lemma)
        item = {"word": lemma}
        gloss = _gloss(row.get(gloss_col, "")) if gloss_col >= 0 else ""
        if gloss:
            item["gloss"] = gloss
        words.append(item)
    return words


def parse_xls(data: bytes) -> list[dict[str, str]]:
    try:
        import xlrd
    except ImportError as exc:
        raise RuntimeError("xls needs xlrd") from exc
    book = xlrd.open_workbook(file_contents=data)
    sheet = book.sheet_by_index(0)
    rows: list[dict[int, str]] = []
    for r in range(sheet.nrows):
        cells: dict[int, str] = {}
        for c in range(sheet.ncols):
            value = sheet.cell_value(r, c)
            if isinstance(value, float) and value == int(value):
                text = str(int(value))
            else:
                text = str(value).strip()
            if text:
                cells[c] = text
        if cells:
            rows.append(cells)
    return _words_from_rows(rows)


def parse_vocab(path: str, data: bytes) -> list[dict[str, str]]:
    lower = path.lower()
    if lower.endswith(".xlsx") or (lower.endswith(".xls") and data[:2] == b"PK"):
        return parse_xlsx(data)
    if lower.endswith(".xls"):
        return parse_xls(data)
    return parse_text(data)


def _http_get(url: str, *, timeout: int = 60) -> bytes:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": UA, "Accept": "*/*"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def _raw_url(base: str, path: str) -> str:
    encoded = "/".join(urllib.parse.quote(part) for part in path.split("/"))
    return f"{base}/{encoded}"


def download_bytes(path: str) -> bytes:
    errors: list[str] = []
    for base in (RAW_BASE, PROXY_BASE):
        url = _raw_url(base, path)
        try:
            data = _http_get(url)
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            errors.append(f"{url}: {exc}")
            continue
        lower = path.lower()
        if lower.endswith(".xlsx") and data[:2] != b"PK":
            errors.append(f"{url}: not a zip ({len(data)} bytes)")
            continue
        if lower.endswith(".xls") and data[:2] != b"PK" and data[:8] != bytes.fromhex("d0cf11e0a1b11ae1"):
            errors.append(f"{url}: not an xls workbook ({len(data)} bytes)")
            continue
        if data[:1] in (b"<", b"{") or data[:15].lower().startswith(b"<!doctype"):
            errors.append(f"{url}: not a vocab file ({len(data)} bytes)")
            continue
        if len(data) < 8:
            errors.append(f"{url}: empty")
            continue
        return data
    raise RuntimeError("; ".join(errors) or "download failed")


def list_source_paths() -> list[str]:
    payload = json.loads(_http_get(TREE_URL, timeout=90).decode("utf-8"))
    tree = payload.get("tree") or []
    paths: list[str] = []
    for item in tree:
        if item.get("type") != "blob":
            continue
        path = str(item.get("path") or "")
        name = path.rsplit("/", 1)[-1].lower()
        if not name.endswith(VOCAB_EXTS):
            continue
        if name.startswith("readme"):
            continue
        paths.append(path)
    paths.sort()
    return paths


def title_of(path: str) -> str:
    name = path.rsplit("/", 1)[-1]
    stem = re.sub(r"\.(xlsx|xls|txt|csv|tsv)$", "", name, flags=re.IGNORECASE).strip()
    return _SPACE_RE.sub(" ", stem)


def write_book(path: str, words: list[dict[str, str]]) -> Path:
    name = path.rsplit("/", 1)[-1]
    bid = book_id(path)
    body = {
        "id": bid,
        "title": title_of(path),
        "kind": "word",
        "examTag": exam_tag(path, name),
        "disclaimer": DISCLAIMER,
        "source": "lilinji/English",
        "sourcePath": path,
        "words": words,
    }
    dest = OUT / f"{bid}.json"
    dest.write_text(
        json.dumps(body, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    return dest


def _self_test() -> None:
    # Minimal inline-string sheet: 单词 / 英音 / 美音 / 释义.
    sheet = """<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="inlineStr"><is><t>单词</t></is></c>
      <c r="B1" t="inlineStr"><is><t>英音</t></is></c>
      <c r="C1" t="inlineStr"><is><t>美音</t></is></c>
      <c r="D1" t="inlineStr"><is><t>释义</t></is></c>
    </row>
    <row r="2">
      <c r="A2" t="inlineStr"><is><t>Ruler</t></is></c>
      <c r="B2" t="inlineStr"><is><t>[ˈruːlə]</t></is></c>
      <c r="C2" t="inlineStr"><is><t>[ˈruːlɚ]</t></is></c>
      <c r="D2" t="inlineStr"><is><t>n. 尺子</t></is></c>
    </row>
    <row r="3">
      <c r="A3" t="inlineStr"><is><t>ruler</t></is></c>
      <c r="D3" t="inlineStr"><is><t>重复</t></is></c>
    </row>
  </sheetData>
</worksheet>
"""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        zf.writestr("xl/worksheets/sheet1.xml", sheet.encode("utf-8"))
    words = parse_xlsx(buf.getvalue())
    assert words == [{"word": "ruler", "gloss": "n. 尺子"}], words
    assert exam_tag("1.全国各大教材版本中小学同步/人教版/人教版三年级起点三年级上.xlsx", "人教版三年级起点三年级上.xlsx") == "PEP"
    assert exam_tag("1.全国各大教材版本中小学同步/牛津版/牛津上海版七年级上册.xlsx", "牛津上海版七年级上册.xlsx") == "JH"
    assert exam_tag(
        "1.全国各大教材版本中小学同步/冀教版/冀教版三年级起点七年级上册.xlsx",
        "冀教版三年级起点七年级上册.xlsx",
    ) == "JH"
    assert exam_tag("1.全国各大教材版本中小学同步/人教版/人教版高中英语必修第一册.xlsx", "人教版高中英语必修第一册.xlsx") == "SH"
    assert exam_tag("2.中考/初中英语大纲词汇.xlsx", "初中英语大纲词汇.xlsx") == "ZK"
    assert exam_tag("2.高考/高考英语大纲词汇表.xlsx", "高考英语大纲词汇表.xlsx") == "GK"
    assert exam_tag("2.高考/高级英语2（第三版）.xlsx", "高级英语2（第三版）.xlsx") == "GK"
    assert exam_tag("9.其他（更多）/KET核心词 巧记速练.xlsx", "KET核心词 巧记速练.xlsx") == "KET"
    assert exam_tag("9.其他（更多）/PET核心词 巧记速练.xlsx", "PET核心词 巧记速练.xlsx") == "PET"
    assert exam_tag("9.其他（更多）/PETS全国等级考试教材第三级.xlsx", "PETS全国等级考试教材第三级.xlsx") != "PET"
    assert exam_tag("9.其他（更多）/FCE核心词 巧记速练.xlsx", "FCE核心词 巧记速练.xlsx") == "FCE"
    assert exam_tag("7.雅思/雅思词汇真经.xlsx", "雅思词汇真经.xlsx") == "IELTS"
    assert exam_tag("7.托福/TOEFL词汇.xlsx", "TOEFL词汇.xlsx") == "TOEFL"
    assert exam_tag("9.扇贝英语（IT）/托福中级词汇.txt", "托福中级词汇.txt") == "TOEFL"
    assert exam_tag("9.扇贝英语（IT）/四级真题核心词汇书.txt", "四级真题核心词汇书.txt") == "CET4"
    assert exam_tag("8.国际英语/剑桥国际英语教程1.xlsx", "剑桥国际英语教程1.xlsx") == "ORIGINAL"
    assert exam_tag(
        "8.国际英语/朗文国际英语教程(Side by Side)第1册.xlsx",
        "朗文国际英语教程(Side by Side)第1册.xlsx",
    ) == "ORIGINAL"
    assert exam_tag("9.其他（更多）/Think 2.xlsx", "Think 2.xlsx") == "ORIGINAL"
    assert exam_tag("9.其他（更多）/Power Up 3.xlsx", "Power Up 3.xlsx") == "ORIGINAL"
    assert exam_tag("9.其他（更多）/国家地理少儿英语.xlsx", "国家地理少儿英语.xlsx") == "ORIGINAL"
    assert exam_tag("8.新概念英语/新概念英语青少版1A.xlsx", "新概念英语青少版1A.xlsx") == "NCE-YLE"
    assert exam_tag("8.新概念英语/新概念英语第二册（新版）.xlsx", "新概念英语第二册（新版）.xlsx") == "NCE"
    text = "instrumental adj.起作用的, 有帮助的\nemerge v.出现\n".encode("utf-8")
    parsed = parse_text(text)
    assert parsed[0]["word"] == "instrumental", parsed
    assert "起作用" in parsed[0]["gloss"]
    assert parsed[1]["word"] == "emerge"
    sample = "2.中考/初中英语大纲词汇.xlsx"
    assert book_id(sample) == "lilinji_" + hashlib.sha1(sample.encode("utf-8")).hexdigest()[:16]
    print("self-test ok", book_id(sample))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--limit", type=int, default=0, help="import only the first N new books")
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--force", action="store_true", help="rewrite JSON that already exists")
    args = parser.parse_args()
    if args.self_test:
        _self_test()
        return 0

    selection = json.loads(Path(__file__).with_name("gaokao_selection.json").read_text(encoding="utf-8"))
    retired_ids = {item["id"] for item in selection["retired"]}
    paths = [path for path in list_source_paths() if book_id(path) not in retired_ids]
    if not paths:
        print("no vault vocab files found", file=sys.stderr)
        return 1
    OUT.mkdir(parents=True, exist_ok=True)
    pending = []
    skipped_existing = 0
    for path in paths:
        dest = OUT / f"{book_id(path)}.json"
        if dest.is_file() and not args.force:
            skipped_existing += 1
            continue
        pending.append(path)
    if args.limit > 0:
        pending = pending[: args.limit]
    print(f"vault files {len(paths)}, already on disk {skipped_existing}, importing {len(pending)} -> {OUT}")
    if not pending:
        print("nothing new to import")
        return 0

    lock = threading.Lock()
    ok = 0
    skipped_empty: list[str] = []
    failed: list[str] = []

    def _one(path: str) -> tuple[str, str, int]:
        data = download_bytes(path)
        words = parse_vocab(path, data)
        if not words:
            raise RuntimeError("parsed 0 words")
        write_book(path, words)
        return path, exam_tag(path, path.rsplit("/", 1)[-1]), len(words)

    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futures = {pool.submit(_one, path): path for path in pending}
        for fut in as_completed(futures):
            path = futures[fut]
            try:
                _, tag, count = fut.result()
            except Exception as exc:  # noqa: BLE001 — keep going and report.
                message = f"{path}: {exc}"
                with lock:
                    if "parsed 0 words" in str(exc):
                        skipped_empty.append(path)
                        print(f"  - skip 0 words {path}", file=sys.stderr)
                    else:
                        failed.append(message)
                        print(f"  ! {message}", file=sys.stderr)
                continue
            with lock:
                ok += 1
                if ok % 40 == 0 or ok == len(pending):
                    print(f"  {ok}/{len(pending)} {title_of(path)} · {count} 词")

    by_tag: dict[str, int] = {}
    for path in pending:
        dest = OUT / f"{book_id(path)}.json"
        if not dest.is_file():
            continue
        tag = exam_tag(path, path.rsplit("/", 1)[-1])
        by_tag[tag] = by_tag.get(tag, 0) + 1
    print(f"wrote {ok}, empty {len(skipped_empty)}, failed {len(failed)}, skipped existing {skipped_existing}")
    for tag, n in sorted(by_tag.items()):
        print(f"  {tag}: {n}")
    if skipped_empty:
        print("EMPTY:")
        for line in skipped_empty:
            print(f"  {line}")
    if failed:
        print("FAILED:", file=sys.stderr)
        for line in failed:
            print(line, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
