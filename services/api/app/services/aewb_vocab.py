"""Transcript word lists and the `.aewb` marketplace stub.

The learner supplies text they already have. This module does not fetch URLs.
"""

from __future__ import annotations

import json
import re

import httpx

from app.services.llm_env import resolve_deepseek

_TOKEN = re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)?")
_TAG = re.compile(r"<[^>]+>|\{[^}]*\}|\[[^\]]{0,40}\]|\([^)]{0,40}\)")
_SPEAKER = re.compile(r"^[A-Z][A-Z0-9 .'’-]{1,24}:\s+")
_NOTE = re.compile(r"^(WEBVTT|NOTE|STYLE|Kind:|Language:)", re.I)
_URL = re.compile(r"https?://\S+", re.I)

_STOP = frozenset(
    """
a an the and or but if as at by for from in into of on onto to with without
is am are was were be been being do does did doing have has had having
i you he she it we they me him her us them my your his its our their
this that these those what which who whom whose
not no nor so than then too very just also only own same
there here when where why how
can could should would will may might must shall
about above after again against all any both each few more most other some such
up down out off over under
well like yeah yes yep okay oh ah uh um hey hi hello gonna wanna gotta nah
im ive youre hes shes were theyre dont doesnt didnt cant wont isnt arent
wasnt werent its i'm you're he's she's we're they're i've you've we've
they've don't doesn't didn't can't won't isn't aren't wasn't weren't
""".split()
)

_GLOSS_PROMPT = (
    "You gloss English lemmas for Chinese learners. "
    "Return JSON only: {\"words\":[{\"word\":\"lemma\",\"gloss\":\"简短中文\","
    "\"example\":\"short clause\"}]}. "
    "Use only the provided lemmas. Gloss in Simplified Chinese, 2-12 characters. "
    "Example must use the lemma and stay under 80 characters. "
    "If unsure, use an empty gloss. Do not add words. Do not fetch anything."
)


def marketplace_stub(payload: dict) -> dict | None:
    """Catalog/file commerce block. Never marks a book as purchasable."""
    raw = payload.get("commerce")
    if raw is None:
        raw = payload.get("marketplace")
    if not isinstance(raw, dict):
        return None
    try:
        price = int(raw.get("priceCents") or 0)
    except (TypeError, ValueError):
        price = 0
    price = max(0, min(price, 1_000_000))
    book_id = str(raw.get("bookId") or payload.get("id") or "").strip()[:80]
    license_name = str(raw.get("license") or "personal").strip()[:40] or "personal"
    currency = str(raw.get("currency") or "CNY").strip()[:8] or "CNY"
    return {
        "bookId": book_id,
        "author": str(raw.get("author") or "").strip()[:80],
        "license": license_name,
        "sku": str(raw.get("sku") or "").strip()[:64],
        "priceCents": price,
        "currency": currency,
        "purchasable": False,
    }


def _clean_line(line: str) -> str:
    text = line.strip()
    if not text or text.startswith("#"):
        return ""
    if _NOTE.match(text):
        return ""
    if text.isdigit():
        return ""
    if "-->" in text:
        return ""
    if text.startswith("Dialogue:"):
        parts = text.split(",")
        if len(parts) >= 10:
            text = ",".join(parts[9:])
    text = _TAG.sub(" ", text)
    text = _SPEAKER.sub("", text, count=1)
    return text.strip()


def _normalize_token(raw: str) -> str:
    word = raw.lower()
    if word.endswith("'s") and len(word) > 3:
        word = word[:-2]
    if len(word) < 3 or word in _STOP:
        return ""
    return word


def extract_transcript_words(text: str, limit: int = 400) -> list[dict]:
    """Unique lowercase content words, most frequent first. Not linguistic lemmas."""
    cap = 400 if limit < 1 else min(limit, 400)
    counts: dict[str, int] = {}
    for line in text.splitlines():
        cleaned = _clean_line(line)
        if not cleaned:
            continue
        for match in _TOKEN.finditer(cleaned):
            token = _normalize_token(match.group(0))
            if not token:
                continue
            counts[token] = counts.get(token, 0) + 1
    ranked = sorted(counts.items(), key=lambda item: (-item[1], item[0]))
    return [{"word": word, "gloss": ""} for word, _count in ranked[:cap]]


def _reject_link_only(text: str) -> str:
    stripped = _URL.sub(" ", text or "")
    compact = re.sub(r"\s+", "", stripped)
    if len(compact) < 12:
        raise ValueError("请粘贴台词或词表正文，不要只提交链接")
    return text


def _parse_gloss_payload(content: str, allowed: set[str]) -> dict[str, tuple[str, str]]:
    text = content.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?", "", text).strip()
        text = re.sub(r"```$", "", text).strip()
    try:
        payload = json.loads(text)
    except json.JSONDecodeError:
        return {}
    if not isinstance(payload, dict):
        return {}
    rows = payload.get("words")
    if not isinstance(rows, list):
        return {}
    out: dict[str, tuple[str, str]] = {}
    for item in rows:
        if not isinstance(item, dict):
            continue
        word = re.sub(r"[^a-z' -]", "", str(item.get("word") or "").strip().lower())
        word = re.sub(r"\s+", " ", word).strip()
        if word not in allowed:
            continue
        gloss = str(item.get("gloss") or "").strip()[:40]
        example = str(item.get("example") or "").strip()[:120]
        out[word] = (gloss, example)
    return out


async def _gloss_lemmas(
    lemmas: list[str],
    excerpt: str,
    llm: dict[str, str],
) -> dict[str, tuple[str, str]]:
    if not lemmas or not llm.get("key"):
        return {}
    allowed = set(lemmas)
    user_msg = (
        "Lemmas:\n"
        + ", ".join(lemmas)
        + "\n\nExcerpt:\n"
        + excerpt[:6000]
    )
    try:
        async with httpx.AsyncClient(timeout=25) as client:
            response = await client.post(
                f"{llm['base'].rstrip('/')}/chat/completions",
                headers={"Authorization": f"Bearer {llm['key']}"},
                json={
                    "model": llm["model"],
                    "temperature": 0.2,
                    "max_tokens": 1200,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": _GLOSS_PROMPT},
                        {"role": "user", "content": user_msg},
                    ],
                },
            )
            response.raise_for_status()
        content = response.json()["choices"][0]["message"]["content"]
    except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError):
        return {}
    if not isinstance(content, str):
        return {}
    return _parse_gloss_payload(content, allowed)


async def build_vocab(*, text: str, title: str, limit: int) -> dict:
    body = _reject_link_only(text)
    words = extract_transcript_words(body, limit=limit)
    if not words:
        raise ValueError("未从正文里识别到可学习的英文单词")
    source = "offline"
    message = "已从正文提取词形。释义服务暂未开通，单词已可导入，释义可稍后补。"
    llm = resolve_deepseek()
    if llm.get("key"):
        glosses = await _gloss_lemmas(
            [item["word"] for item in words[:80]],
            body[:6000],
            llm,
        )
        if glosses:
            source = "deepseek"
            message = "已用云端模型补上中文释义。"
            for item in words:
                pair = glosses.get(item["word"])
                if not pair:
                    continue
                gloss, example = pair
                if gloss:
                    item["gloss"] = gloss
                if example:
                    item["example"] = example
        else:
            message = "释义服务暂未完成，已保留提取出的单词。"
    return {
        "format": "aewb",
        "version": 1,
        "source": source,
        "title": (title or "")[:80],
        "words": words,
        "commerce": {
            "bookId": "",
            "author": "",
            "license": "personal",
            "sku": "",
            "priceCents": 0,
            "currency": "CNY",
            "purchasable": False,
        },
        "message": message,
    }
