#!/usr/bin/env python3
"""Translate scanned-magazine TapBook English into Simplified Chinese.

Fills page zhText, sentence translationZh, and clean word meaningZh from the
English OCR. Keys stay in services/api/.env (DeepSeek / DashScope); the App
never sees them.

Examples:
  python tools/reading/translate_magazine_tapbooks.py --root /opt/acquireenglish/services/api/media/reading/tapbooks
  python tools/reading/translate_magazine_tapbooks.py --root tools/tapbook/.work/magazines --book tap-mg-020
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import sys
from pathlib import Path

import httpx

_SCRIPT = Path(__file__).resolve()
ROOT = _SCRIPT.parents[2] if len(_SCRIPT.parents) > 2 else _SCRIPT.parent
PLACEHOLDERS = frozenset({"", "（待译）", "(待译)", "待译", "[待译]"})
CJK_RE = re.compile(r"[\u4e00-\u9fff]")
TSV_RE = re.compile(r"\d+\t\d+\t\d+")
TSV_LINE_RE = re.compile(
    r"^\d+\t\d+\t\d+\t\d+\t\d+\t\d+\t\d+\t\d+\t\d+\t\d+\t[\d.]+\t(.+)$"
)
TOKEN_RE = re.compile(r"^[A-Za-z][A-Za-z'\-]{0,32}$")
NUM_RE = re.compile(r"\d+(?:\.\d+)?")
PAGE_BATCH = 12
WORD_BATCH = 20


def _load_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def llm_config() -> tuple[str, str, str]:
    files = [
        _load_env_file(Path("/opt/acquireenglish/tools/oral_coach/.env")),
        _load_env_file(Path("/opt/acquireenglish/services/api/.env")),
        _load_env_file(ROOT / "tools" / "oral_coach" / ".env"),
        _load_env_file(ROOT / "services" / "api" / ".env"),
    ]
    merged: dict[str, str] = {}
    for item in files:
        merged.update({k: v for k, v in item.items() if v})
    for key, value in os.environ.items():
        if value and key not in merged:
            merged[key] = value

    deepseek = (merged.get("DEEPSEEK_API_KEY") or "").strip()
    openai = (merged.get("OPENAI_API_KEY") or "").strip()
    dash = (merged.get("DASHSCOPE_API_KEY") or "").strip()
    if deepseek:
        key = deepseek
        base = (
            merged.get("DEEPSEEK_BASE_URL")
            or merged.get("OPENAI_BASE_URL")
            or "https://api.deepseek.com/v1"
        )
        model = merged.get("DEEPSEEK_MODEL") or merged.get("OPENAI_MODEL") or "deepseek-chat"
    elif openai:
        key = openai
        base = merged.get("OPENAI_BASE_URL") or "https://api.openai.com/v1"
        model = merged.get("OPENAI_MODEL") or "gpt-4o-mini"
    elif dash:
        key = dash
        base = "https://dashscope.aliyuncs.com/compatible-mode/v1"
        model = merged.get("DASHSCOPE_MODEL") or "qwen-plus"
    else:
        raise RuntimeError("No DEEPSEEK/OPENAI/DASHSCOPE key for translation")
    return key, base.rstrip("/"), model


def has_chinese(text: str) -> bool:
    return bool(CJK_RE.search(text or ""))


def looks_like_ocr_dump(text: str) -> bool:
    raw = text or ""
    if "\t" in raw or TSV_RE.search(raw):
        return True
    nums = NUM_RE.findall(raw)
    letters = re.findall(r"[A-Za-z\u4e00-\u9fff]{2,}", raw)
    return len(nums) >= 8 and len(nums) > len(letters)


def needs_translation(text: str) -> bool:
    cleaned = (text or "").strip()
    if cleaned in PLACEHOLDERS:
        return True
    if looks_like_ocr_dump(cleaned):
        return True
    return not has_chinese(cleaned)


def clean_token(text: str) -> str:
    token = re.sub(r"^[^\w]+|[^\w]+$", "", (text or "").strip(), flags=re.UNICODE)
    return token


def looks_like_real_word(token: str) -> bool:
    raw = (token or "").strip()
    if not TOKEN_RE.match(raw):
        return False
    low = raw.casefold()
    if low in {"a", "i", "ok", "tv", "dvd"}:
        return True
    if len(raw) <= 2:
        return False
    return bool(re.search(r"[aeiouy]", raw, re.I))


def looks_like_tsv(text: str) -> bool:
    return looks_like_ocr_dump(text)


def extract_english_tokens(text: str) -> list[str]:
    tokens: list[str] = []
    raw = text or ""
    if looks_like_ocr_dump(raw):
        for line in raw.splitlines():
            match = TSV_LINE_RE.match(line.strip())
            piece = match.group(1) if match else line
            for part in re.findall(r"[A-Za-z][A-Za-z'\-]{0,32}", piece):
                token = clean_token(part)
                if TOKEN_RE.match(token):
                    tokens.append(token)
        return tokens
    for part in re.findall(r"[A-Za-z][A-Za-z'\-]{0,32}", raw):
        token = clean_token(part)
        if TOKEN_RE.match(token):
            tokens.append(token)
    return tokens


def page_english(page: dict) -> str:
    words = page.get("words") or []
    tokens: list[str] = []
    for item in words:
        if not isinstance(item, dict):
            continue
        tokens.extend(extract_english_tokens(str(item.get("text") or "")))
    reconstructed = " ".join(tokens).strip()
    raw_text = str(page.get("enText") or "")
    if looks_like_ocr_dump(raw_text):
        dumped = " ".join(extract_english_tokens(raw_text)).strip()
        return dumped or reconstructed
    raw = re.sub(r"\s+", " ", raw_text).strip()
    if raw:
        return raw
    return reconstructed


def sentence_english(page: dict, sentence: dict) -> str:
    words = page.get("words") or []
    start = int(sentence.get("wordStart") or 0)
    end = int(sentence.get("wordEnd") or 0)
    tokens: list[str] = []
    for item in words[start:end]:
        if not isinstance(item, dict):
            continue
        token = clean_token(str(item.get("text") or ""))
        if token:
            tokens.append(token)
    extracted: list[str] = []
    for token in tokens:
        extracted.extend(extract_english_tokens(token))
    text = " ".join(extracted).strip()
    return text or page_english(page)


def iter_books(
    root: Path,
    only: str | None,
    *,
    from_book: str | None = None,
    to_book: str | None = None,
) -> list[Path]:
    books: list[Path] = []
    if not root.is_dir():
        raise FileNotFoundError(root)
    for child in sorted(root.iterdir()):
        if not child.is_dir() or not child.name.startswith("tap-mg-"):
            continue
        if only and child.name != only:
            continue
        if from_book and child.name < from_book:
            continue
        if to_book and child.name > to_book:
            continue
        book_json = child / "book.json"
        if book_json.is_file():
            books.append(book_json)
    return books


async def translate_batch(
    client: httpx.AsyncClient,
    *,
    key: str,
    base: str,
    model: str,
    texts: list[str],
    kind: str,
) -> list[str]:
    if kind == "word":
        instruction = (
            "Translate each word into a short Simplified Chinese gloss "
            "for English learners. The source may be English or another Latin-"
            "script language such as Afrikaans. Always answer in Simplified "
            "Chinese characters. Return JSON {\"translations\": [...]} with "
            "exactly the same order and length. No explanations."
        )
    else:
        instruction = (
            "Translate each English magazine passage into natural Simplified "
            "Chinese for English learners. Keep meaning accurate. If a line is "
            "OCR noise, translate only the readable English. Return JSON "
            "{\"translations\": [...]} with exactly the same order and length. "
            "No explanations."
        )
    last_error: Exception | None = None
    for attempt in range(1, 5):
        try:
            response = await client.post(
                f"{base}/chat/completions",
                headers={"Authorization": f"Bearer {key}"},
                json={
                    "model": model,
                    "temperature": 0,
                    "messages": [
                        {"role": "system", "content": instruction},
                        {
                            "role": "user",
                            "content": json.dumps(texts, ensure_ascii=False),
                        },
                    ],
                    "response_format": {"type": "json_object"},
                },
                timeout=120,
            )
            response.raise_for_status()
            content = response.json()["choices"][0]["message"]["content"]
            data = json.loads(content)
            rows = data.get("translations")
            if not isinstance(rows, list):
                for value in data.values():
                    if isinstance(value, list) and len(value) == len(texts):
                        rows = value
                        break
            if not isinstance(rows, list) or len(rows) != len(texts):
                raise ValueError("bad translation length")
            out: list[str] = []
            for index, row in enumerate(rows):
                if not isinstance(row, str) or not row.strip():
                    raise ValueError(f"empty translation at {index}")
                cleaned = row.strip()
                if not has_chinese(cleaned):
                    raise ValueError(f"non-Chinese translation at {index}")
                out.append(cleaned)
            return out
        except Exception as exc:  # noqa: BLE001
            last_error = exc
            await asyncio.sleep(1.5 * attempt)
    if len(texts) > 1:
        mid = max(1, len(texts) // 2)
        left = await translate_batch(
            client, key=key, base=base, model=model, texts=texts[:mid], kind=kind
        )
        right = await translate_batch(
            client, key=key, base=base, model=model, texts=texts[mid:], kind=kind
        )
        return left + right
    # Last resort for a single noisy OCR line: ask for plain Chinese.
    try:
        response = await client.post(
            f"{base}/chat/completions",
            headers={"Authorization": f"Bearer {key}"},
            json={
                "model": model,
                "temperature": 0,
                "messages": [
                    {
                        "role": "system",
                        "content": "把下面英文译成简体中文。只输出译文，不要解释。",
                    },
                    {"role": "user", "content": texts[0]},
                ],
            },
            timeout=120,
        )
        response.raise_for_status()
        content = str(response.json()["choices"][0]["message"]["content"] or "").strip()
        if has_chinese(content):
            return [content]
    except Exception as exc:  # noqa: BLE001
        last_error = exc
    raise RuntimeError(f"translate_batch failed: {last_error}")


def write_book(path: Path, book: dict) -> None:
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(book, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)


async def translate_book(
    client: httpx.AsyncClient,
    book_path: Path,
    *,
    key: str,
    base: str,
    model: str,
    skip_words: bool,
    lemma_cache: dict[str, str],
) -> dict[str, int]:
    book = json.loads(book_path.read_text(encoding="utf-8"))
    pages = [page for page in (book.get("pages") or []) if isinstance(page, dict)]
    stats = {"pages": 0, "sentences": 0, "words": 0}

    pending_pages: list[tuple[dict, str]] = []
    pending_sentences: list[tuple[dict, str]] = []
    pending_words: list[tuple[dict, str]] = []

    for page in pages:
        english = page_english(page)
        if not english:
            if needs_translation(str(page.get("zhText") or "")):
                page["zhText"] = ""
            continue
        if needs_translation(str(page.get("zhText") or "")):
            pending_pages.append((page, english))
        for sentence in page.get("sentences") or []:
            if not isinstance(sentence, dict):
                continue
            if needs_translation(str(sentence.get("translationZh") or "")):
                pending_sentences.append((sentence, sentence_english(page, sentence)))
        if skip_words:
            continue
        for word in page.get("words") or []:
            if not isinstance(word, dict):
                continue
            token = clean_token(str(word.get("text") or ""))
            if not TOKEN_RE.match(token):
                extracted = extract_english_tokens(str(word.get("text") or ""))
                token = extracted[0] if len(extracted) == 1 else ""
            if not TOKEN_RE.match(token) or not looks_like_real_word(token):
                if not has_chinese(str(word.get("meaningZh") or "")):
                    word["meaningZh"] = ""
                continue
            cached = lemma_cache.get(token.casefold())
            if cached:
                word["meaningZh"] = cached
                continue
            if needs_translation(str(word.get("meaningZh") or "")):
                pending_words.append((word, token))

    async def fill(pairs: list[tuple[dict, str]], field: str, kind: str, batch: int) -> int:
        done = 0
        for offset in range(0, len(pairs), batch):
            chunk = pairs[offset : offset + batch]
            texts = [text for _, text in chunk]
            try:
                translated = await translate_batch(
                    client, key=key, base=base, model=model, texts=texts, kind=kind
                )
            except Exception as exc:  # noqa: BLE001
                print(
                    f"{book_path.parent.name} {field} batch failed: {exc}",
                    flush=True,
                )
                continue
            for (target, source), zh in zip(chunk, translated):
                target[field] = zh
                if field == "meaningZh":
                    lemma_cache[source.casefold()] = zh
                done += 1
            write_book(book_path, book)
            print(
                f"{book_path.parent.name} {field} {done}/{len(pairs)}",
                flush=True,
            )
        return done

    stats["pages"] = await fill(pending_pages, "zhText", "passage", PAGE_BATCH)
    stats["sentences"] = await fill(
        pending_sentences, "translationZh", "passage", PAGE_BATCH
    )
    stats["words"] = await fill(pending_words, "meaningZh", "word", WORD_BATCH)
    write_book(book_path, book)
    return stats


async def run(args: argparse.Namespace) -> int:
    key, base, model = llm_config()
    books = iter_books(
        args.root,
        args.book,
        from_book=args.from_book,
        to_book=args.to_book,
    )
    if args.limit > 0:
        books = books[: args.limit]
    if not books:
        print("no magazine book.json found", flush=True)
        return 1
    print(f"translating {len(books)} books via {model}", flush=True)
    totals = {"pages": 0, "sentences": 0, "words": 0}
    lemma_cache: dict[str, str] = {}
    async with httpx.AsyncClient() as client:
        for book_path in books:
            stats = await translate_book(
                client,
                book_path,
                key=key,
                base=base,
                model=model,
                skip_words=args.skip_words,
                lemma_cache=lemma_cache,
            )
            for key_name, value in stats.items():
                totals[key_name] += value
            print(f"done {book_path.parent.name} {stats}", flush=True)
    print(f"all done {totals}", flush=True)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--book", type=str, default="")
    parser.add_argument("--from-book", type=str, default="")
    parser.add_argument("--to-book", type=str, default="")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--skip-words", action="store_true")
    args = parser.parse_args()
    args.book = args.book.strip() or None
    args.from_book = args.from_book.strip() or None
    args.to_book = args.to_book.strip() or None
    return asyncio.run(run(args))


if __name__ == "__main__":
    sys.exit(main())
