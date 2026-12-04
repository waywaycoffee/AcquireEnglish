"""CMUdict 音素示范提示。

与 App 端 `tools/gen_word_phonemes.py` 使用同一套选音规则：从美式发音里挑出
最值得示范的 1~2 个音（中文里没有的、易混的优先），供数字人音素卡使用。

服务端存在的意义是覆盖 App 本地静态表之外的词（语料随时会新增），
本地表命中就不必请求这里。

数据：CMUdict（BSD 2-Clause），压缩后随仓库分发于 `data/cmudict.dict.gz`。
"""

from __future__ import annotations

import gzip
import threading
from pathlib import Path

VERSION = "cmudict-0.7b"

# ARPAbet -> 数字人可示范的 12 个音
PHONE_MAP: dict[str, str] = {
    "TH": "/θ/",
    "DH": "/ð/",
    "SH": "/ʃ/",
    "CH": "/tʃ/",
    "F": "/f/",
    "V": "/v/",
    "L": "/l/",
    "R": "/r/",
    "ER": "/r/",
    "W": "/w/",
    "AE": "/æ/",
    "IY": "/iː/",
    "UW": "/uː/",
}

# 示范价值顺序：中文里没有的音优先，其次是易混的唇齿音，最后是元音与 /w/
PRIORITY: tuple[str, ...] = (
    "/θ/", "/ð/", "/ʃ/", "/tʃ/", "/f/", "/v/", "/r/", "/l/",
    "/æ/", "/iː/", "/uː/", "/w/",
)

# 这三个音太常见，只在词首或紧邻重读元音时才算候选
NEEDS_STRESS = frozenset({"/l/", "/r/", "/w/"})

VOWELS = frozenset({
    "AA", "AE", "AH", "AO", "AW", "AY", "EH", "ER",
    "EY", "IH", "IY", "OW", "OY", "UH", "UW",
})

MAX_HINTS = 2

_DICT_PATH = Path(__file__).resolve().parents[2] / "data" / "cmudict.dict.gz"


def _base(phone: str) -> str:
    return "".join(ch for ch in phone if not ch.isdigit())


def _stress(phone: str) -> int:
    for ch in phone:
        if ch.isdigit():
            return int(ch)
    return 0


def _hints_for_pron(phones: list[str]) -> list[str]:
    present = {PHONE_MAP[_base(p)] for p in phones if _base(p) in PHONE_MAP}
    near: set[str] = set()
    for i, p in enumerate(phones):
        ph = PHONE_MAP.get(_base(p))
        if ph not in NEEDS_STRESS:
            continue
        # ER 本身就是 r 化元音（bird / arrest），不需要邻接条件
        if _base(p) == "ER":
            near.add(ph)
            continue
        at_head = i == 0
        prev_stressed = (
            i > 0 and _base(phones[i - 1]) in VOWELS and _stress(phones[i - 1]) == 1
        )
        next_stressed = (
            i + 1 < len(phones)
            and _base(phones[i + 1]) in VOWELS
            and _stress(phones[i + 1]) == 1
        )
        if at_head or prev_stressed or next_stressed:
            near.add(ph)

    ordered: list[str] = []
    for ph in PRIORITY:
        if ph not in present:
            continue
        if ph in NEEDS_STRESS and ph not in near:
            continue
        if ph not in ordered:
            ordered.append(ph)
    return ordered[:MAX_HINTS]


class _Lexicon:
    """懒加载的 CMUdict 索引：word -> [发音, ...]，每个发音是音素列表。"""

    def __init__(self) -> None:
        self._table: dict[str, list[list[str]]] | None = None
        self._lock = threading.Lock()

    def table(self) -> dict[str, list[list[str]]]:
        if self._table is not None:
            return self._table
        with self._lock:
            if self._table is not None:
                return self._table
            table: dict[str, list[list[str]]] = {}
            with gzip.open(_DICT_PATH, "rt", encoding="utf-8") as fh:
                for raw in fh:
                    line = raw.split("#")[0].strip()
                    if not line or line.startswith(";;;"):
                        continue
                    parts = line.split()
                    table.setdefault(parts[0].lower(), []).append(parts[1:])
            self._table = table
            return table

    def reload(self) -> None:
        """测试用：丢弃已加载的数据。"""
        with self._lock:
            self._table = None


lexicon = _Lexicon()


def normalize(word: str) -> str:
    """只保留 a-z，与 App 端 phonemesForWord 的归一化一致。"""
    return "".join(ch for ch in (word or "").lower() if "a" <= ch <= "z")


def hints_for_word(word: str) -> list[str]:
    """返回该词最值得示范的音，词典无此词或 12 音都不含时返回空列表。"""
    w = normalize(word)
    if not w:
        return []
    prons = lexicon.table().get(w)
    if not prons:
        return []
    best: list[str] = []
    for pron in prons:
        hs = _hints_for_pron(pron)
        if not hs:
            continue
        if not best:
            best = hs
            continue
        if PRIORITY.index(hs[0]) < PRIORITY.index(best[0]):
            best = hs
        elif PRIORITY.index(hs[0]) == PRIORITY.index(best[0]) and len(hs) > len(best):
            best = hs
    return best


def hints_for_words(words: list[str]) -> tuple[dict[str, list[str]], list[str]]:
    """批量查询：返回 (命中词 -> 提示音, 未命中词原样列表)。"""
    hints: dict[str, list[str]] = {}
    missing: list[str] = []
    for raw in words:
        w = normalize(raw)
        if not w:
            continue
        hs = hints_for_word(w)
        if hs:
            hints[w] = hs
        elif raw not in missing:
            missing.append(raw)
    return hints, missing
