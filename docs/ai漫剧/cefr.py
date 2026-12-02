#!/usr/bin/env python3
"""CEFR 定级与每章词数上限。

- 词书自带词条 cefr 字段（atlas 系列）：按众数定级。
- 其余按 examTag 映射到 CEFR。
- 每章不同词上限：A1=10 A2=20 B1=30 B2=40 C1=50 C2=80。
- 全书核心词数 = 8 章 × 上限 / 7（保证每词可跨 7 章、每章不超上限）。
"""
from __future__ import annotations

import collections
from pathlib import Path

LEVELS = ["A1", "A2", "B1", "B2", "C1", "C2"]
CAP = {"A1": 10, "A2": 20, "B1": 30, "B2": 40, "C1": 50, "C2": 80}
CHAPTERS = 8
REPEAT = 7  # 每词至少跨几个不同章出现

# examTag -> CEFR（按中国英语学习体系对应）
TAG_LEVEL = {
    "PEP3": "A1", "PEP": "A1", "K12": "A1", "JH": "A1", "NCE-YLE": "A1",
    "NCE1": "A1", "CHUNK": "A1", "SPEAK": "A1", "WEEKLY": "A1", "PATTERN": "A1",
    "ZK": "A2", "KET": "A2", "NCE2": "A2", "HF1K": "A2", "IDIOM": "A2",
    "GK": "B1", "PET": "B1", "NCE": "B1", "NCE3": "B1", "SH": "B1",
    "HF2K": "B1", "HF3K": "B1",
    "CET4": "B2", "CET6": "B2", "FCE": "B2", "BEC": "B2", "TOEIC": "B2",
    "IELTS": "B2", "TOEFL": "B2", "KY": "B2", "GRAD": "B2", "COLLEGE": "B2",
    "NCE4": "B2", "OTHER": "B2",
    "TEM4": "C1", "TEM8": "C1", "GMAT": "C1",
    "GRE": "C2", "PHD": "C2",
}


def level_of(book: dict) -> str:
    """用词书自带的词条 cefr 众数，否则按 examTag 映射。"""
    cnt = collections.Counter(
        w.get("cefr") for w in book.get("words", [])
        if isinstance(w, dict) and w.get("cefr") in LEVELS
    )
    if cnt:
        return cnt.most_common(1)[0][0]
    tag = (book.get("examTag") or "").strip().upper()
    if tag in TAG_LEVEL:
        return TAG_LEVEL[tag]
    if "-" in tag:
        suffix = tag.rsplit("-", 1)[-1]
        if suffix in LEVELS:
            return suffix
    return "B2"


def words_for(level: str) -> int:
    """全书核心词数：8 章每章不超上限，每词跨 7 章 → 8*cap/7。"""
    return max(8, int(CHAPTERS * CAP[level] / REPEAT))


def per_chapter_cap(level: str) -> int:
    return CAP[level]
