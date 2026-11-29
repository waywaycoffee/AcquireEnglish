"""Post-generation checks for serial manga chapters (design doc §6)."""

from __future__ import annotations

import re
from typing import Any

from app.services.curriculum_vocab import CurriculumVocabIndex, get_index

_WORD_RE = re.compile(r"[A-Za-z][A-Za-z']*")

# Tiny closed-class English that may appear in Chinese narrative without being "target".
_FUNCTION = frozenset(
    {
        "a",
        "an",
        "the",
        "and",
        "or",
        "but",
        "to",
        "of",
        "in",
        "on",
        "at",
        "for",
        "with",
        "by",
        "from",
        "as",
        "is",
        "are",
        "was",
        "were",
        "be",
        "been",
        "am",
        "i",
        "you",
        "he",
        "she",
        "it",
        "we",
        "they",
        "my",
        "your",
        "his",
        "her",
        "its",
        "our",
        "their",
        "this",
        "that",
        "these",
        "those",
        "not",
        "no",
        "yes",
        "do",
        "does",
        "did",
        "have",
        "has",
        "had",
        "will",
        "would",
        "can",
        "could",
        "should",
        "may",
        "might",
        "must",
        "if",
        "then",
        "so",
        "than",
        "too",
        "very",
        "just",
        "about",
        "into",
        "over",
        "under",
        "up",
        "down",
        "out",
        "off",
        "me",
        "him",
        "us",
        "them",
        "who",
        "what",
        "when",
        "where",
        "why",
        "how",
        "all",
        "some",
        "any",
        "each",
        "every",
        "one",
        "two",
        "three",
        "ok",
        "oh",
        "hi",
        "hello",
        "please",
        "thanks",
        "thank",
    }
)


def extract_english_lemmas(text: str) -> list[str]:
    return [m.group(0).lower() for m in _WORD_RE.finditer(text or "")]


def check_target_coverage(content: str, target_words: list[str]) -> list[str]:
    lower = (content or "").lower()
    missing: list[str] = []
    for w in target_words:
        lemma = (w or "").strip().lower()
        if not lemma:
            continue
        if lemma not in lower:
            missing.append(lemma)
    return missing


def find_out_of_vocab(
    content: str,
    *,
    target_words: set[str],
    used_vocab: set[str],
    index: CurriculumVocabIndex | None = None,
) -> list[str]:
    """English lemmas not in target/used/function/curriculum whitelist."""
    idx = index or get_index()
    if not idx.loaded:
        idx.load_from_csv()
    allowed = {w.lower() for w in target_words} | {w.lower() for w in used_vocab} | _FUNCTION
    suspects: list[str] = []
    seen: set[str] = set()
    for lemma in extract_english_lemmas(content):
        if lemma in seen or lemma in allowed:
            continue
        tag = idx.classify(lemma).tag
        if tag in {"level2", "level3", "extend"}:
            continue
        seen.add(lemma)
        suspects.append(lemma)
    return suspects


def validate_chapter(
    *,
    content: str,
    target_words: list[str],
    used_vocab: list[str],
    vocab_list: list[Any] | None = None,
    index: CurriculumVocabIndex | None = None,
) -> dict[str, Any]:
    targets = [w.strip().lower() for w in target_words if (w or "").strip()]
    used = [w.strip().lower() for w in used_vocab if (w or "").strip()]
    missing = check_target_coverage(content, targets)
    out = find_out_of_vocab(
        content,
        target_words=set(targets),
        used_vocab=set(used),
        index=index,
    )
    vocab_mismatch = False
    if vocab_list is not None:
        listed: list[str] = []
        for item in vocab_list:
            if isinstance(item, dict):
                listed.append(str(item.get("word") or "").strip().lower())
            else:
                listed.append(str(item or "").strip().lower())
        listed = [w for w in listed if w]
        vocab_mismatch = sorted(listed) != sorted(targets)

    # Soft: allow up to 2 out-of-vocab tokens before failing hard (LLM noise).
    hard_out = out if len(out) > 2 else []
    passed = not missing and not hard_out and not vocab_mismatch
    return {
        "missing_target": missing,
        "out_of_vocab": out,
        "vocab_mismatch": vocab_mismatch,
        "passed": passed,
    }
