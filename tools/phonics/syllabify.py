#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
syllabify.py — 英语音节划分参考实现（可直接接入后端 / 离线批处理 / Cursor 工程）

分层流水线：
    L1 规范化        _clean()
    L2 例外词典      EXCEPTIONS
    L3 形态学        Consonant+le / -tion 类后缀 / 前缀 / 屈折后缀
    L4 正字法规则    VCV、VCCV、V/V、legality 回退
    L5 音素层        syllabify_phones() — Legality Principle（需自备音素串）

用法：
    python3 syllabify.py information                    # 单词，输出 JSON
    python3 syllabify.py rabbit camel tiger            # 批量
    python3 syllabify.py --selftest                    # 跑内置黄金集，打印准确率

注意：本实现是「规则层」的参考版本，用于验证流程与定位规则冲突。
生产环境必须叠加 CMUdict / Moby Hyphenator 词典层，见配套规范文档第 2、9 章。
"""
from __future__ import annotations

import json
import re
import sys
from typing import Dict, List, Optional, Tuple

VOWEL_CHARS = "aeiou"
CONS_CHARS = "bcdfghjklmnpqrstvwxz"

# ---------------------------------------------------------------------------
# 常量表
# ---------------------------------------------------------------------------

# 常见的「一个音节」元音字母组合（用于合并元音组）
TEAMS = {
    "ai", "ay", "au", "aw", "ea", "ee", "ei", "ey", "eu", "ew",
    "ie", "oa", "oe", "oi", "oo", "ou", "ow", "oy", "ue", "ui", "uy", "eau",
}

# 不可拆分的辅音二合字母（整段归属前一音节）
DIGRAPH_CONS = {"sh", "ch", "th", "ph", "wh", "ck", "gh", "ng"}

# 合法的词首辅音丛（正字法层）。生产环境应由语料统计生成，而非手写。
LEGAL_ONSETS = {
    "b", "c", "d", "f", "g", "h", "j", "k", "l", "m", "n", "p", "q", "r",
    "s", "t", "v", "w", "x", "y", "z",
    "bl", "br", "ch", "chr", "cl", "cr", "dr", "dw", "fl", "fr", "gl", "gr",
    "gu", "kn", "ph", "pl", "pr", "ps", "qu", "rh", "sc", "sch", "scr", "sh",
    "sk", "sl", "sm", "sn", "sp", "sph", "spl", "spr", "squ", "st", "str",
    "sw", "th", "thr", "tr", "tw", "wh", "wr",
}

# 名词性/派生后缀：整体作为一个音节（-tion 类）
CLUSTER_SUFFIXES = ("cious", "tious", "tial", "cial", "tion", "sion", "ture", "sure", "cian")

# 前缀（长前缀必须排在短前缀之前）
PREFIXES = (
    "counter", "under", "inter", "trans", "super", "multi", "semi", "anti",
    "auto", "post", "fore", "over", "non", "mis", "dis", "sub", "in", "im",
    "un", "re", "out",
)

# 例外词典（规则层无法覆盖的高频词，必须人工维护）
EXCEPTIONS: Dict[str, List[str]] = {
    "every": ["ev", "ery"],
    "chocolate": ["choc", "o", "late"],
    "vegetable": ["veg", "e", "ta", "ble"],
    "business": ["busi", "ness"],
    "isle": ["isle"],
    "science": ["sci", "ence"],
    "quiet": ["qui", "et"],
    "create": ["cre", "ate"],
    "poem": ["po", "em"],
    "queue": ["queue"],
    "people": ["peo", "ple"],
    # Teaching lexicon (aligned with apps/mobile english_syllabify.dart)
    "motivate": ["mo", "ti", "vate"],
    "information": ["in", "for", "ma", "tion"],
    "beautiful": ["beau", "ti", "ful"],
    "different": ["dif", "fer", "ent"],
    "important": ["im", "por", "tant"],
    "remember": ["re", "mem", "ber"],
    "computer": ["com", "pu", "ter"],
    "elephant": ["el", "e", "phant"],
    "umbrella": ["um", "brel", "la"],
    "hospital": ["hos", "pi", "tal"],
    "sandwich": ["sand", "wich"],
    "camel": ["cam", "el"],
    "family": ["fam", "i", "ly"],
    "orange": ["or", "ange"],
    "water": ["wa", "ter"],
    "little": ["lit", "tle"],
}

# ---------------------------------------------------------------------------
# L1 规范化
# ---------------------------------------------------------------------------


def _clean(word: str) -> str:
    """剥离标点、空格，保留字母（词内连字符按空格处理）。"""
    return re.sub(r"[^A-Za-z]", "", word)


# ---------------------------------------------------------------------------
# L4 基础：元音识别 / 元音组切分 / 切点选择
# ---------------------------------------------------------------------------


def _is_vowel(w: str, i: int) -> bool:
    ch = w[i]
    if ch in VOWEL_CHARS:
        if ch == "u":
            # qu / gu 中的 u 不独立成音节核心
            if i > 0 and w[i - 1] == "q":
                return False
            if i > 0 and w[i - 1] == "g" and i + 1 < len(w) and w[i + 1] in VOWEL_CHARS:
                return False
        return True
    if ch == "y":
        if i == 0:
            return False                      # yes / you 的词首 y 是辅音
        nxt = w[i + 1] if i + 1 < len(w) else ""
        if nxt and nxt in VOWEL_CHARS:
            return False                      # canyon 的 y 是滑音，归下一音节首
        return True                           # gym / happy / myth 的 y 是元音
    return False


def _vowel_groups(w: str) -> List[Tuple[int, int]]:
    """返回元音组 (start, end) 闭区间列表；非元音字母组合会拆成独立组。"""
    n = len(w)
    flags = [_is_vowel(w, i) for i in range(n)]

    # 词尾不发音的 e
    if n >= 3 and flags[n - 1] and w[-1] == "e" and not flags[n - 2] and any(flags[:-1]):
        flags[n - 1] = False

    groups: List[Tuple[int, int]] = []
    i = 0
    while i < n:
        if not flags[i]:
            i += 1
            continue
        j = i
        while j + 1 < n and flags[j + 1]:
            j += 1
        run = w[i:j + 1]
        if len(run) == 1 or run in TEAMS:
            groups.append((i, j))
        else:                                  # io / ia / eo 等 → 各自成音节
            for k in range(i, j + 1):
                groups.append((k, k))
        i = j + 1
    return groups


def _cut(c: str, off: int) -> Tuple[int, Optional[str]]:
    """给定两元音组之间的辅音串 c，返回切点绝对下标与风险标记。"""
    if not c:
        return off, "rule:vv"
    if len(c) == 1:
        if c in ("x", "r"):
            return off + 1, None               # x 归前；r 控制音节收尾
        return off, "vcv_single"               # 默认开音节，歧义需词典裁决
    if c in DIGRAPH_CONS:
        return off + len(c), None
    if len(c) == 2:
        if c == "qu":
            return off + 1, None               # liquid → liq-uid
        if c[0] in "bcdfgkpt" and c[1] in "lrwy":
            return off + 1, "vcv_blend"        # se-cret / ap-ron 类歧义
        return off + 1, None
    # 三辅音及以上：取最长合法词首丛，剩余作前音节尾
    for k in range(len(c), 0, -1):
        if k < len(c) and c[-k:] in LEGAL_ONSETS:
            return off + (len(c) - k), None
    return off + 1, "cluster_fallback"


def _general(w: str) -> Tuple[List[str], List[str], float]:
    """纯正字法规则切分（不含形态学）。"""
    groups = _vowel_groups(w)
    if len(groups) <= 1:
        return [w], [], 0.0
    out: List[str] = []
    notes: List[str] = []
    pen = 0.0
    start = 0
    for g1, g2 in zip(groups, groups[1:]):
        cut, flag = _cut(w[g1[1] + 1:g2[0]], g1[1] + 1)
        out.append(w[start:cut])
        start = cut
        if flag:
            notes.append(flag)
            pen += 0.12
    out.append(w[start:])
    return [s for s in out if s], notes, pen


# ---------------------------------------------------------------------------
# L3 形态学
# ---------------------------------------------------------------------------


def _is_cle(w: str) -> bool:
    return (
        len(w) >= 5
        and w.endswith("le")
        and w[-3] in CONS_CHARS
        and any(ch in VOWEL_CHARS for ch in w[: len(w) - 3])
    )


def _split_cle(w: str) -> Tuple[str, str]:
    """Consonant+le：从 -le 前的辅音串里取最长合法 onset 归属 -le。"""
    run_start = len(w) - 3
    while run_start - 1 >= 0 and w[run_start - 1] in CONS_CHARS:
        run_start -= 1
    run = w[run_start:len(w) - 2]              # 'le' 之前的辅音串
    k = 1
    for cand in range(len(run), 0, -1):
        if run[-cand:] in LEGAL_ONSETS:
            k = cand
            break
    return w[:len(w) - 2 - k], w[len(w) - 2 - k:]


def _split_word(w: str, depth: int = 0) -> Tuple[List[str], List[str], float]:
    low = w.lower()

    # L2 例外词典
    if low in EXCEPTIONS:
        return list(EXCEPTIONS[low]), ["exception_lexicon"], 0.0

    # L3-a Consonant+le
    if _is_cle(low):
        stem, last = _split_cle(low)
        if stem:
            syl, notes, pen = _split_word(stem, depth + 1)
            return syl + [last], notes + ["rule:consonant_le"], pen

    # L3-b -tion / -ture 类整体后缀
    for suf in CLUSTER_SUFFIXES:
        if low.endswith(suf) and len(low) - len(suf) >= 2:
            stem = low[: -len(suf)]
            syl, notes, pen = _split_word(stem, depth + 1)
            return syl + [suf], notes + ["rule:cluster_suffix"], pen

    # L3-c 屈折后缀 -ing / -ed / -es（仅首层，避免把 ques 拆成 qu+s）
    if depth == 0 and low.endswith("ing") and len(low) >= 5:
        stem = low[:-3]
        syl, notes, pen = _split_word(stem, depth + 1)
        return syl + ["ing"], notes + ["rule:suffix_ing"], pen
    if depth == 0 and low.endswith("ed") and len(low) >= 4:
        stem = low[:-2]
        syl, notes, pen = _split_word(stem, depth + 1)
        if syl[-1][-1] in "td":
            return syl + ["ed"], notes + ["rule:suffix_ed_syllabic"], pen
        return [syl[0]] + syl[1:-1] + [syl[-1] + "ed"], notes, pen
    if depth == 0 and low.endswith("es") and len(low) >= 4:
        stem = low[:-2]
        syl, notes, pen = _split_word(stem, depth + 1)
        if stem[-1:] in ("s", "x", "z", "c", "g") or stem.endswith(("ch", "sh", "ss")):
            return syl + ["es"], notes + ["rule:suffix_es_syllabic"], pen
        return [syl[0]] + syl[1:-1] + [syl[-1] + "s"], notes, pen

    # L3-d 前缀
    for p in PREFIXES:
        if low.startswith(p) and len(low) - len(p) >= 4:
            rest = low[len(p):]
            if rest[0] in VOWEL_CHARS:
                continue
            syl, notes, pen = _split_word(rest, depth + 1)
            head = _general(p)[0]
            return head + syl, notes + ["rule:prefix"], pen + 0.05

    # L4 纯规则
    return _general(low)


# ---------------------------------------------------------------------------
# 音节类型标注（调试 / 展示用，近似）
# ---------------------------------------------------------------------------


def _syllable_type(syl: str) -> str:
    s = syl.lower()
    if re.search(r"[aeiou]r$|[aeiou]r[^aeiouy]", s):
        return "r_controlled"
    if len(s) >= 3 and s.endswith("le") and s[0] in CONS_CHARS:
        return "consonant_le"
    if any(t in s for t in TEAMS):
        return "vowel_team"
    if len(s) >= 3 and s.endswith("e") and s[-2] in CONS_CHARS:
        return "vce"
    if s[-1] in CONS_CHARS:
        return "closed"
    if s[-1] in VOWEL_CHARS or s[-1] == "y":
        return "open"
    return "other"


def _strategy(notes: List[str]) -> str:
    if "exception_lexicon" in notes:
        return "exception_lexicon"
    if any(n.startswith("rule:") for n in notes):
        return "morphology_rule"
    return "orthographic_rule"


# ---------------------------------------------------------------------------
# 公共 API
# ---------------------------------------------------------------------------


def syllabify(word: str) -> Dict[str, object]:
    """正字法音节划分。返回可直接入库 / 售前的 JSON 结构。"""
    original = word
    w = _clean(word).lower()
    if not w:
        return {"word": original, "syllables": [], "ok": False, "error": "empty"}

    syl, notes, pen = _split_word(w)
    confidence = round(max(0.30, 0.97 - pen), 2)

    return {
        "word": original,
        "normalized": w,
        "strategy": _strategy(notes),
        "confidence": confidence,
        "syllables": syl,
        "display": "-".join(syl),
        "syllable_count": len(syl),
        "syllable_types": [_syllable_type(s) for s in syl],
        "review_required": confidence < 0.85,
        "notes": notes,
    }


# ---------------------------------------------------------------------------
# L5 音素层：Legality Principle（Kahn 1976 / Bartlett et al. 2009）
# ---------------------------------------------------------------------------

ARPABET_VOWELS = {
    "AA", "AE", "AH", "AO", "AW", "AY", "EH", "ER", "EY",
    "IH", "IY", "OW", "OY", "UH", "UW", "AX", "IX", "UX",
    "AA0", "AA1", "AA2", "AE0", "AE1", "AE2", "AH0", "AH1", "AH2",
    "AO0", "AO1", "AO2", "EH0", "EH1", "EH2", "ER0", "ER1", "ER2",
    "IH0", "IH1", "IH2", "IY0", "IY1", "IY2", "OW0", "OW1", "OW2",
    "UH0", "UH1", "UH2", "UW0", "UW1", "UW2",
}


def _is_vowel_phone(p: str) -> bool:
    return p.rstrip("0123456789") in {v.rstrip("0123456789") for v in ARPABET_VOWELS}


def syllabify_phones(
    phones: List[str],
    legal_onsets: Optional[set] = None,
) -> List[List[str]]:
    """
    对音素串做切分（Legality Principle）。

    legal_onsets 必须是「本词典中真实出现过的词首辅音丛」集合，
    最稳妥的做法是从 CMUdict 统计生成，而不是手写。传入 None 时退化为单辅音 onset。
    """
    onsets = legal_onsets or set()
    if not any(_is_vowel_phone(p) for p in phones):
        return [phones]

    nuclei = [i for i, p in enumerate(phones) if _is_vowel_phone(p)]
    boundaries: List[int] = []
    for a, b in zip(nuclei, nuclei[1:]):
        cluster = phones[a + 1:b]
        cut = b
        for k in range(len(cluster), 0, -1):
            if k < len(cluster) and "".join(cluster[-k:]) in onsets:
                cut = a + 1 + (len(cluster) - k)
                break
        else:
            if len(cluster) >= 1 and ("".join(cluster) in onsets):
                cut = a + 1
        boundaries.append(cut)

    out, start = [], 0
    for cut in boundaries:
        out.append(phones[start:cut])
        start = cut
    out.append(phones[start:])
    return out


# ---------------------------------------------------------------------------
# 自测：黄金集（期望值按 Merriam-Webster 词条断行，冲突项已剔除）
# ---------------------------------------------------------------------------

GOLDEN = {
    "rabbit": "rab-bit", "camel": "cam-el", "happy": "hap-py",
    "bottle": "bot-tle", "table": "ta-ble", "apple": "ap-ple",
    "uncle": "un-cle", "sparkle": "spar-kle", "nation": "na-tion",
    "action": "ac-tion", "motion": "mo-tion", "question": "ques-tion",
    "picture": "pic-ture", "nature": "na-ture", "capture": "cap-ture",
    "famous": "fa-mous", "mountain": "moun-tain", "window": "win-dow",
    "yellow": "yel-low", "teacher": "teach-er", "washer": "wash-er",
    "pocket": "pock-et", "chicken": "chick-en", "monster": "mon-ster",
    "misty": "mis-ty", "napkin": "nap-kin", "basket": "bas-ket",
    "problem": "prob-lem", "system": "sys-tem", "garden": "gar-den",
    "morning": "morn-ing", "children": "chil-dren", "pumpkin": "pump-kin",
    "sandwich": "sand-wich", "breakfast": "break-fast", "hospital": "hos-pi-tal",
    "banana": "ba-na-na", "potato": "po-ta-to", "tomato": "to-ma-to",
    "computer": "com-pu-ter", "remember": "re-mem-ber",
    "information": "in-for-ma-tion", "important": "im-por-tant",
    "different": "dif-fer-ent", "beautiful": "beau-ti-ful",
    "elephant": "el-e-phant", "umbrella": "um-brel-la",
    "apricot": "ap-ri-cot", "oxygen": "ox-y-gen",
}


def _selftest() -> int:
    ok = 0
    misses = []
    for w, expected in GOLDEN.items():
        got = syllabify(w)["display"]
        if got == expected:
            ok += 1
        else:
            misses.append((w, expected, got))
    total = len(GOLDEN)
    print(f"golden set: {ok}/{total} = {ok / total:.1%}")
    for w, exp, got in misses:
        print(f"  MISS {w:<14} expect={exp:<18} got={got}")
    return 0


def main(argv: List[str]) -> int:
    if not argv or argv[0] in ("--selftest", "-t"):
        return _selftest()
    for w in argv:
        print(json.dumps(syllabify(w), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
#（注：内容由AI生成）
