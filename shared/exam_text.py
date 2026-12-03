"""试卷文本清洗：OCR 结果进拆卷模型前的统一预处理。

只做机械清洗，不做语义改写，保证可回溯：
- 去页眉页脚、页码、水印
- 合并断行拆开的英文单词
- 统一选项前缀与标点
"""

from __future__ import annotations

import re

_PAGE_NO_PATTERNS = (
    re.compile(r'^\s*[-—–]?\s*\d{1,3}\s*[-—–]?\s*$'),
    re.compile(r'^\s*(?:Page|PAGE|page)\s*\d{1,3}(?:\s*(?:of|/)\s*\d{1,3})?\s*$'),
    re.compile(r'^\s*第\s*\d{1,3}\s*页(?:\s*共\s*\d{1,3}\s*页)?\s*$'),
)
_WATERMARKS = (
    re.compile(r'[（(]?\s*(?:爱快英语|绝密★启用前|内部资料|仅供教学使用)\s*[）)]?'),
)
# 页眉页脚整行丢弃（避免只删掉关键词、留下「·母卷」这类残片）
_WATERMARK_LINE_HINTS = ('绝密★启用前', '内部资料', '仅供教学使用')
_FOOTER_HINTS = re.compile(
    r'^(?:参考答案|答案与解析|试题解析|听力原文|听力材料)\s*$'
)

_OPTION_PREFIX = re.compile(r'^\s*([A-Ga-g])\s*[、,，:：.．]\s*')
_QUOTES = str.maketrans({'“': '"', '”': '"', '‘': "'", '’': "'", '．': '.'})

# 单词被断行拆开：inter-\nnational / con-\ncerning
_HYPHEN_BREAK = re.compile(r'([A-Za-z]{2,})-\s*\n\s*([a-z]{2,})')
# 纯英文行之间直接换行（未带连字符），只在两侧都是完整小写词且不以标点结尾时合并
_SOFT_BREAK = re.compile(r'([a-z,;])\n([a-z])')


def strip_page_noise(text: str) -> str:
    lines: list[str] = []
    for line in text.replace('\r\n', '\n').replace('\r', '\n').split('\n'):
        stripped = line.strip()
        if not stripped:
            lines.append('')
            continue
        if any(p.match(stripped) for p in _PAGE_NO_PATTERNS):
            continue
        if any(hint in stripped for hint in _WATERMARK_LINE_HINTS):
            continue
        for pattern in _WATERMARKS:
            stripped = pattern.sub('', stripped).strip()
        if not stripped:
            continue
        if _FOOTER_HINTS.match(stripped):
            continue
        lines.append(stripped)
    return '\n'.join(lines)


def dehyphenate(text: str) -> str:
    """把跨行拆开的英文单词接回去。"""
    text = _HYPHEN_BREAK.sub(lambda m: m.group(1) + m.group(2), text)

    def soft(match: re.Match[str]) -> str:
        left, right = match.group(1), match.group(2)
        return left + right

    return _SOFT_BREAK.sub(soft, text)


def normalize_options(text: str) -> str:
    """选项统一成 `A. text`，一行一个选项。"""
    lines = []
    for line in text.split('\n'):
        stripped = line.strip()
        match = _OPTION_PREFIX.match(stripped)
        if match:
            key = match.group(1).upper()
            rest = _OPTION_PREFIX.sub('', stripped, count=1).strip()
            lines.append(f'{key}. {rest}')
        else:
            lines.append(line)
    return '\n'.join(lines)


def normalize_punctuation(text: str) -> str:
    text = text.translate(_QUOTES)
    text = re.sub(r'[ \t]+', ' ', text)
    text = re.sub(r'\n{3,}', '\n\n', text)
    return text.strip()


def clean_text(raw: str) -> str:
    """完整清洗链路，幂等。"""
    if not raw:
        return ''
    text = strip_page_noise(raw)
    text = dehyphenate(text)
    text = normalize_options(text)
    text = normalize_punctuation(text)
    return text


def count_questions(text: str) -> int:
    """按行首题号估算题量，只用于给导入进度一个大致分母。"""
    return len(re.findall(r'^\s*(?:第\s*)?\d{1,3}\s*[.、．]', text, re.MULTILINE))
