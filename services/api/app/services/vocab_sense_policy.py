"""多义词高频核心释义约束：漫剧提示词 + 消歧兜底 + 人工覆盖键。

词书侧多数条目只有扁平 gloss；本模块把「；/; /、」拆成 1–3 个核心释义，
并按 freq_rank 排序。正文内嵌翻译只用语境义；卡片可展示全部核心义。
"""

from __future__ import annotations

import re
from typing import Any

# Lexical overlap stand-in until embedding similarity is wired.
SIM_THRESHOLD = 0.08

POLYSEMY_CONSTRAINT_PROMPT = """
【多义词释义约束规则】
1. 每个目标单词仅使用预先词库绑定的 1–3 个最高频核心释义（见本轮词表 core_senses / 括号内候选）。禁止自行检索、选用列表之外的偏僻义、古义和专业小众释义。
2. 选词逻辑：优先匹配剧情上下文，在核心释义候选池中选出适配本句语境的释义；上下文信息不足、无法区分语义时，固定选用 freq_rank=1（最高频）释义。
3. 展示区分：漫剧/短剧正文内嵌翻译只标注【本句语境含义】；配套单词复习卡片展示该词全部 1–3 个核心释义，并高亮本章使用的语境义。
4. 同词跨章节策略：同一个单词可在不同剧情场景切换不同核心释义，实现多义轮换复现；但不刻意强行切换，以剧情自然通顺为前提。
5. 禁止行为：不要优先选用顺位靠后的释义（例如 air 优先「空气」，无神态气场相关剧情时不能直接选用「态度」）。
6. vocab_list.meaning 与正文【lemma 释义】必须一致，且必须落在该词 core_senses 内；拿不准时一律用 freq_rank=1。
""".strip()

_SPLIT_RE = re.compile(r"[；;、|/]+")
_POS_PREFIX_RE = re.compile(
    r"^(?:"
    r"n\.|v\.|vt\.|vi\.|adj\.|adv\.|prep\.|conj\.|pron\.|num\.|art\.|int\.|"
    r"名词|动词|形容词|副词|介词|连词"
    r")\s*",
    re.IGNORECASE,
)


def _clean_sense_text(raw: str) -> str:
    text = (raw or "").strip()
    text = _POS_PREFIX_RE.sub("", text).strip(" ，,.-—")
    return text[:80]


def parse_core_senses(
    gloss: str,
    *,
    max_senses: int = 3,
    explicit: list[Any] | None = None,
) -> list[dict[str, Any]]:
    """Build up to ``max_senses`` core senses with freq_rank / is_core.

    Preference order:
    1. Explicit senses list from syllabus (dicts with meaning/gloss, or strings)
    2. Split flattened gloss by ；/; /、
    """
    out: list[dict[str, Any]] = []
    if explicit:
        for item in explicit:
            if isinstance(item, dict):
                meaning = _clean_sense_text(
                    str(item.get("meaning") or item.get("gloss") or item.get("zh") or "")
                )
                if not meaning:
                    continue
                rank = int(item.get("freq_rank") or item.get("freqRank") or (len(out) + 1))
                is_core = bool(item.get("is_core", item.get("isCore", True)))
                if not is_core:
                    continue
                out.append(
                    {
                        "meaning": meaning,
                        "freq_rank": max(1, rank),
                        "is_core": True,
                        "pos": str(item.get("pos") or "").strip()[:20],
                    }
                )
            elif isinstance(item, str):
                meaning = _clean_sense_text(item)
                if meaning:
                    out.append(
                        {
                            "meaning": meaning,
                            "freq_rank": len(out) + 1,
                            "is_core": True,
                            "pos": "",
                        }
                    )
            if len(out) >= max_senses:
                break

    if not out:
        parts = [p for p in _SPLIT_RE.split(gloss or "") if p.strip()]
        if not parts and (gloss or "").strip():
            parts = [gloss]
        for i, part in enumerate(parts[:max_senses], start=1):
            meaning = _clean_sense_text(part)
            if not meaning:
                continue
            out.append(
                {
                    "meaning": meaning,
                    "freq_rank": i,
                    "is_core": True,
                    "pos": "",
                }
            )

    out.sort(key=lambda s: int(s.get("freq_rank") or 99))
    # Re-number ranks densely 1..n for prompt stability.
    for i, sense in enumerate(out[:max_senses], start=1):
        sense["freq_rank"] = i
        sense["is_core"] = True
    return out[:max_senses]


def primary_meaning(senses: list[dict[str, Any]], fallback: str = "") -> str:
    if not senses:
        return (fallback or "").strip()[:80]
    ordered = sorted(senses, key=lambda s: int(s.get("freq_rank") or 99))
    return str(ordered[0].get("meaning") or fallback).strip()[:80]


def enrich_word_row(row: dict[str, Any]) -> dict[str, Any]:
    """Attach core_senses + lock meaning to freq_rank=1 when missing/ambiguous."""
    gloss = str(row.get("meaning") or row.get("gloss") or "").strip()
    explicit = row.get("senses") or row.get("core_senses") or row.get("pos_list")
    # pos_list may be Doubao-style nested; flatten if needed.
    flat_explicit: list[Any] | None = None
    if isinstance(explicit, list) and explicit:
        if isinstance(explicit[0], dict) and "senses" in explicit[0]:
            flat_explicit = []
            for pos_block in explicit:
                if not isinstance(pos_block, dict):
                    continue
                for sense in pos_block.get("senses") or []:
                    if isinstance(sense, dict):
                        sense = dict(sense)
                        sense.setdefault("pos", pos_block.get("pos") or "")
                        flat_explicit.append(sense)
        else:
            flat_explicit = list(explicit)

    senses = parse_core_senses(gloss, explicit=flat_explicit)
    meaning = primary_meaning(senses, fallback=gloss)
    out = dict(row)
    out["meaning"] = meaning[:120]
    out["core_senses"] = senses
    return out


def format_target_words_for_prompt(target_words: list[dict[str, Any]]) -> str:
    """Human-readable line for LLM user/system prompts."""
    parts: list[str] = []
    for item in target_words:
        word = str(item.get("word") or "").strip()
        if not word:
            continue
        senses = item.get("core_senses")
        if not isinstance(senses, list) or not senses:
            senses = parse_core_senses(str(item.get("meaning") or ""))
        if senses:
            cand = " / ".join(
                f"{int(s.get('freq_rank') or i)}.{s.get('meaning')}"
                for i, s in enumerate(senses, start=1)
            )
            default = primary_meaning(senses, fallback=str(item.get("meaning") or ""))
            parts.append(f"{word}[核心:{cand}|默认:{default}]")
        else:
            meaning = str(item.get("meaning") or "").strip()
            parts.append(f"{word}({meaning})" if meaning else word)
    return ", ".join(parts)


def _token_set(text: str) -> set[str]:
    chars = re.findall(r"[\u4e00-\u9fff]+|[a-zA-Z]+", (text or "").lower())
    tokens: set[str] = set()
    for chunk in chars:
        if re.fullmatch(r"[a-zA-Z]+", chunk):
            if len(chunk) >= 2:
                tokens.add(chunk)
            continue
        # Chinese: unigrams + bigrams
        tokens.add(chunk)
        for i in range(len(chunk) - 1):
            tokens.add(chunk[i : i + 2])
        for ch in chunk:
            if ch.strip():
                tokens.add(ch)
    return tokens


def embedding_similarity(context: str, meaning: str) -> float:
    """Lightweight stand-in for embedding_similarity until vector model is wired."""
    a = _token_set(context)
    b = _token_set(meaning)
    if not a or not b:
        return 0.0
    inter = len(a & b)
    if inter <= 0:
        return 0.0
    return inter / float(len(a | b))


def disambiguate_word(
    target_word: str,
    context: str,
    word_dict: dict[str, Any],
    *,
    sim_threshold: float = SIM_THRESHOLD,
) -> dict[str, Any]:
    """Pick one core sense for ``target_word`` given sentence/chapter context.

    Mirrors the Doubao pseudocode: only ``is_core`` senses; fall back to
    freq_rank=1 when similarity is below threshold.
    """
    del target_word  # lemma available for logging/call sites; selection uses senses
    senses = word_dict.get("core_senses")
    if not isinstance(senses, list) or not senses:
        # Doubao-shaped: pos_list[0].senses
        pos_list = word_dict.get("pos_list")
        if isinstance(pos_list, list) and pos_list:
            first = pos_list[0] if isinstance(pos_list[0], dict) else {}
            senses = [
                s
                for s in (first.get("senses") or [])
                if isinstance(s, dict) and bool(s.get("is_core", True))
            ]
        else:
            senses = parse_core_senses(str(word_dict.get("meaning") or word_dict.get("gloss") or ""))

    core = [s for s in senses if isinstance(s, dict) and bool(s.get("is_core", True))]
    if not core:
        meaning = primary_meaning([], fallback=str(word_dict.get("meaning") or ""))
        return {"meaning": meaning, "freq_rank": 1, "is_core": True, "pos": ""}
    if len(core) == 1:
        return dict(core[0])

    scored: list[tuple[float, dict[str, Any]]] = []
    for sense in core:
        score = embedding_similarity(context, str(sense.get("meaning") or ""))
        scored.append((score, sense))
    best_score, best_sense = max(scored, key=lambda x: x[0])
    if best_score < sim_threshold:
        ordered = sorted(core, key=lambda s: int(s.get("freq_rank") or 99))
        return dict(ordered[0])
    return dict(best_sense)


def clamp_meaning_to_core(
    meaning: str,
    core_senses: list[dict[str, Any]],
    *,
    context: str = "",
) -> str:
    """Ensure a generated gloss stays inside the core pool (prefer contextual pick)."""
    senses = [s for s in core_senses if isinstance(s, dict)]
    if not senses:
        return (meaning or "").strip()[:80]
    cleaned = _clean_sense_text(meaning)
    for sense in senses:
        sm = _clean_sense_text(str(sense.get("meaning") or ""))
        if cleaned and (cleaned == sm or cleaned in sm or sm in cleaned):
            return sm
    picked = disambiguate_word("", context or cleaned, {"core_senses": senses})
    return str(picked.get("meaning") or primary_meaning(senses))[:80]


def sense_override_key(
    *,
    book_id: str,
    chapter_num: int,
    lemma: str,
    sentence_id: str = "",
) -> str:
    """Stable key for manual gloss overrides (single sentence or whole chapter)."""
    lemma_n = re.sub(r"[^a-z'-]+", "", (lemma or "").strip().lower())
    sid = (sentence_id or "").strip() or "*"
    return f"{(book_id or '').strip()}#{int(chapter_num)}#{lemma_n}#{sid}"
