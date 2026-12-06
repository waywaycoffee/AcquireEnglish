"""Shared vocab novels: book×genre once, DeepSeek T-W1 (定稿版 v1.0), all users can read."""

from __future__ import annotations

import asyncio
import json
import logging
import re
import time
from typing import Any
from urllib.parse import unquote

import httpx
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services import shared_vocab_novel_store as store
from app.services.llm_env import resolve_deepseek
from app.services.novel_writing import DISABLED_DETAIL, novel_writing_enabled
from app.services.serial_chapter_validator import validate_chapter
from app.services.syllabus_books import load_book_json
from app.services.vocab_novel_prompts import (
    CHAPTER_LEMMA_CAPACITY,
    DENSITY_TIERS,
    GENRE_IDS,
    GENRES,
    MIN_EXPOSURE_TARGET,
    PLOT_STRUCTURE_IDS,
    build_chapter_system,
    build_chapter_user,
    default_plot_structure,
    genre_hook,
    resolve_density_plan,
)
from app.services.vocab_sense_policy import clamp_meaning_to_core, enrich_word_row

# 单本一次跑完的章节上限；超过需 confirm_long_run=true。
LONG_RUN_CHAPTER_LIMIT = 100

router = APIRouter(prefix="/learning", tags=["learning"])
log = logging.getLogger(__name__)
_slots = asyncio.Semaphore(2)
_active_workers: set[str] = set()
_resume_lock = asyncio.Lock()
# Catalog clients poll while novels generate; do not scan/resume on every GET.
_RESUME_TTL_SEC = 30.0
_resume_last_at = 0.0

_GLOSS_INLINE_RE = re.compile(
    r"\*\*([A-Za-z][A-Za-z']*)\*\*(?:\s*\([^)]*\))?"
)
# Canonical inline gloss chip: 【dizzy 晕眩的】
_GLOSS_CHIP_RE = re.compile(
    r"【\s*([A-Za-z][A-Za-z']*)\s+([^】]+?)\s*】"
)
_FORMAT_B_HEADER_RE = re.compile(
    r"第\s*(\d+)\s*章\s*[｜|]\s*本章亮点[：:]\s*【?([^】\n]*)】?",
    re.MULTILINE,
)
_FORMAT_B_BODY_RE = re.compile(
    r"正文[：:]\s*\n?(.*?)(?=\n\s*本章词表|\n\s*本章悬念|\Z)",
    re.DOTALL,
)
_FORMAT_B_VOCAB_RE = re.compile(
    r"本章词表[^\n]*\n(.*?)(?=\n\s*本章悬念|\Z)",
    re.DOTALL,
)
_FORMAT_B_CLIFF_RE = re.compile(
    r"本章悬念[：:]\s*【?([^】\n]*)】?",
)
_VOCAB_LINE_RE = re.compile(
    r"^\s*([A-Za-z][A-Za-z'-]*)\s*/\s*([^/]*?)\s*/\s*([^/]*?)\s*/\s*(\d+)\s*/\s*(\d+)\s*$"
)


class EnqueueBody(BaseModel):
    book_id: str = Field(..., min_length=1, max_length=128)
    genres: list[str] = Field(default_factory=list, max_length=40)
    # Optional debug cap; omit to generate the full planned_chapters once.
    target_chapters: int | None = Field(default=None, ge=1, le=5000)
    density_tier: int | None = Field(default=None, ge=1, le=5)
    daily_chapters: int | None = Field(default=None, ge=1, le=10)
    target_days: int | None = Field(default=None, ge=1, le=3650)
    plot_structure: str | None = Field(default=None, max_length=40)
    known_words: list[str] = Field(default_factory=list, max_length=5000)
    # 单本超过 100 章属于高消耗批量任务（每章一次 4k token 请求），
    # 必须显式确认，避免误点把额度一次性烧光。
    confirm_long_run: bool = False


def _book_words(book: dict) -> list[dict[str, Any]]:
    raw = book.get("words")
    if not isinstance(raw, list):
        return []
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in raw:
        if isinstance(item, dict):
            w = str(item.get("word") or "").strip().lower()
            gloss = str(item.get("gloss") or item.get("meaning") or "").strip()
            pos = str(item.get("pos") or item.get("part_of_speech") or "").strip()
            row: dict[str, Any] = {
                "word": w,
                "meaning": gloss[:120],
                "gloss": gloss[:120],
            }
            if pos:
                row["pos"] = pos[:20]
            for key in ("senses", "core_senses", "pos_list"):
                if item.get(key) is not None:
                    row[key] = item.get(key)
        elif isinstance(item, str):
            w = item.strip().lower()
            row = {"word": w, "meaning": "", "gloss": ""}
        else:
            continue
        w = re.sub(r"[^a-z'-]+", "", str(row.get("word") or ""))
        if len(w) < 2 or w in seen:
            continue
        seen.add(w)
        row["word"] = w
        out.append(enrich_word_row(row))
    return out


def _strip_inline_glosses(content: str) -> str:
    """Keep bare English lemmas only: strip **word**, 【word 释义】, word（释义）."""
    text = content or ""
    text = _GLOSS_INLINE_RE.sub(r"\1", text)
    text = _GLOSS_CHIP_RE.sub(r"\1", text)
    text = re.sub(
        r"\b([A-Za-z][A-Za-z']+)\s*[（(][^）)]{1,40}[）)]",
        r"\1",
        text,
    )
    return text


def _missing_target_lemmas(content: str, target_words: list[dict[str, str]]) -> list[str]:
    body = (content or "").lower()
    missing: list[str] = []
    for item in target_words:
        w = str(item.get("word") or "").strip().lower()
        w = re.sub(r"[^a-z'-]+", "", w)
        if len(w) < 2:
            continue
        if w not in body:
            missing.append(w)
    return missing


def _snippet_around(text: str, start: int, end: int, *, radius: int = 36) -> str:
    """Compact bilingual context window around a lemma hit."""
    left = max(0, start - radius)
    right = min(len(text), end + radius)
    chunk = text[left:right].replace("\n", " ").strip()
    if left > 0:
        chunk = "…" + chunk
    if right < len(text):
        chunk = chunk + "…"
    return chunk[:180]


def _lemma_occurrences_in_novel(
    novel_id: str,
    lemma: str,
    *,
    exposure: dict[str, int] | None = None,
    max_per_chapter: int = 6,
    max_total: int = 80,
) -> dict[str, Any]:
    """Scan chapter bodies for word-boundary hits of one lemma."""
    word = re.sub(r"[^a-z'-]+", "", (lemma or "").strip().lower())
    empty = {
        "word": word,
        "meaning": "",
        "pos": "",
        "occurrence_count": 0,
        "chapter_count": 0,
        "exposure_count": int((exposure or {}).get(word, 0)),
        "occurrences": [],
    }
    if len(word) < 2:
        return empty
    pattern = re.compile(rf"(?i)\b{re.escape(word)}\b")
    chapters = store.list_chapters_for_scan(novel_id)
    hits: list[dict[str, Any]] = []
    chapter_ids: set[int] = set()
    meaning = ""
    pos = ""
    for ch in chapters:
        content = _strip_inline_glosses(str(ch.get("content") or ""))
        if not content:
            continue
        ch_num = int(ch.get("chapter_num") or 0)
        ch_title = str(ch.get("chapter_title") or f"第{ch_num}章").strip()
        # Prefer latest vocab gloss for this lemma.
        for bucket_key in ("vocab_list", "target_words"):
            for item in ch.get(bucket_key) or []:
                if not isinstance(item, dict):
                    continue
                w = str(item.get("word") or "").strip().lower()
                if w != word:
                    continue
                m = str(item.get("meaning") or item.get("gloss") or "").strip()
                p = str(item.get("pos") or "").strip()
                if m:
                    meaning = m[:120]
                if p:
                    pos = p[:20]
        local = 0
        for m in pattern.finditer(content):
            if local >= max_per_chapter or len(hits) >= max_total:
                break
            start = m.start()
            end = m.end()
            hits.append(
                {
                    "chapter_num": ch_num,
                    "chapter_title": ch_title,
                    "offset": start,
                    "end_offset": end,
                    "snippet": _snippet_around(content, start, end),
                    "matched": content[start:end],
                }
            )
            chapter_ids.add(ch_num)
            local += 1
        if len(hits) >= max_total:
            break
    expo = int((exposure or {}).get(word, 0))
    return {
        "word": word,
        "meaning": meaning,
        "pos": pos,
        "occurrence_count": len(hits),
        "chapter_count": len(chapter_ids),
        "exposure_count": max(expo, len(hits)),
        "occurrences": hits,
    }


def _slice_new_targets(
    words: list[dict[str, str]],
    *,
    used: set[str],
    known: set[str],
    per_chapter: int,
) -> tuple[list[dict[str, str]], int]:
    """Pick unused lemmas for new-word quota; return (picked, gap_count)."""
    if per_chapter <= 0 or not words:
        return [], per_chapter
    picked: list[dict[str, str]] = []
    for item in words:
        w = item["word"]
        if w in used or w in known:
            continue
        picked.append(item)
        if len(picked) >= per_chapter:
            break
    gap = max(0, per_chapter - len(picked))
    return picked, gap


def _recurrence_candidates(
    *,
    chapter_num: int,
    exposure: dict[str, int],
    first_seen: dict[str, int],
    known: set[str],
    limit: int = 80,
    min_exposure: int = MIN_EXPOSURE_TARGET,
) -> list[dict[str, Any]]:
    """Prefer lemmas still below the soft exposure target (default ≥7).

    Dense chapters (~100 lemma slots) pack recurrence without inflating
    total chapter count into the thousands.
    """
    out: list[dict[str, Any]] = []
    for word, count in exposure.items():
        if word in known:
            continue
        first = int(first_seen.get(word) or 0)
        if first <= 0:
            continue
        # At least one chapter gap after first appearance.
        if chapter_num - first < 1:
            continue
        if int(count) >= int(min_exposure):
            continue
        out.append(
            {
                "word": word,
                "exposure": int(count),
                "first_chapter": first,
            }
        )
    # Lowest exposure first, then oldest first-seen.
    out.sort(key=lambda r: (r["exposure"], r["first_chapter"], r["word"]))
    return out[:limit]


def _allow_known_this_chapter(chapter_num: int, known: set[str]) -> list[str]:
    """≤1 known word every 8 chapters."""
    if not known or chapter_num % 8 != 1:
        return []
    return [next(iter(sorted(known)))]


def _parse_format_b_text(text: str) -> dict[str, Any] | None:
    raw = (text or "").strip()
    if not raw or "正文" not in raw:
        return None
    header = _FORMAT_B_HEADER_RE.search(raw)
    body_m = _FORMAT_B_BODY_RE.search(raw)
    if body_m is None:
        return None
    content = body_m.group(1).strip()
    if len(content) < 40:
        return None
    vocab_list: list[dict[str, Any]] = []
    vocab_m = _FORMAT_B_VOCAB_RE.search(raw)
    if vocab_m:
        for line in vocab_m.group(1).splitlines():
            line = line.strip()
            if not line or line.startswith("（") or line.startswith("("):
                continue
            m = _VOCAB_LINE_RE.match(line)
            if not m:
                # tolerate "word / meaning" short lines
                parts = [p.strip() for p in line.split("/")]
                if len(parts) >= 2 and re.match(r"^[A-Za-z]", parts[0]):
                    vocab_list.append(
                        {
                            "word": parts[0].lower(),
                            "pos": parts[1] if len(parts) > 2 else "",
                            "meaning": parts[2] if len(parts) > 2 else parts[1],
                            "chapter_count": int(parts[3]) if len(parts) > 3 and parts[3].isdigit() else 1,
                            "exposure_count": int(parts[4]) if len(parts) > 4 and parts[4].isdigit() else 1,
                        }
                    )
                continue
            vocab_list.append(
                {
                    "word": m.group(1).lower(),
                    "pos": m.group(2).strip()[:20],
                    "meaning": m.group(3).strip()[:120],
                    "chapter_count": int(m.group(4)),
                    "exposure_count": int(m.group(5)),
                }
            )
    cliff_m = _FORMAT_B_CLIFF_RE.search(raw)
    chapter_num = int(header.group(1)) if header else 0
    highlight = (header.group(2).strip() if header else "")[:200]
    cliffhanger = (cliff_m.group(1).strip() if cliff_m else "")[:400]
    title = f"第{chapter_num}章" if chapter_num else "本章"
    return {
        "chapter_num": chapter_num,
        "chapter_title": title,
        "highlight": highlight or title,
        "content": content,
        "vocab_list": vocab_list,
        "cliffhanger": cliffhanger,
        "story_synopsis": cliffhanger or content[:120],
        "gap_report": "",
    }


def _normalize_vocab_item(
    item: dict[str, Any],
    *,
    core_senses: list[dict[str, Any]] | None = None,
    context: str = "",
) -> dict[str, Any] | None:
    w = str(item.get("word") or "").strip().lower()
    w = re.sub(r"[^a-z'-]+", "", w)
    if len(w) < 2:
        return None
    meaning = str(item.get("meaning") or item.get("gloss") or "").strip()[:120]
    if core_senses:
        meaning = clamp_meaning_to_core(meaning, core_senses, context=context)
    pos = str(item.get("pos") or item.get("part_of_speech") or "").strip()[:20]
    try:
        chapter_count = int(item.get("chapter_count") or item.get("count") or 1)
    except (TypeError, ValueError):
        chapter_count = 1
    try:
        exposure_count = int(item.get("exposure_count") or item.get("exposure") or chapter_count)
    except (TypeError, ValueError):
        exposure_count = chapter_count
    out: dict[str, Any] = {
        "word": w,
        "pos": pos,
        "meaning": meaning,
        "chapter_count": max(1, chapter_count),
        "exposure_count": max(1, exposure_count),
    }
    if core_senses:
        out["core_senses"] = core_senses
    rank = item.get("sense_freq_rank")
    if rank is not None:
        try:
            out["sense_freq_rank"] = int(rank)
        except (TypeError, ValueError):
            pass
    return out


def _normalize_payload(
    payload: object,
    target_words: list[dict[str, Any]],
    *,
    exposure: dict[str, int] | None = None,
) -> dict[str, Any] | None:
    data: dict[str, Any] | None
    if isinstance(payload, str):
        data = _parse_format_b_text(payload)
    elif isinstance(payload, dict):
        # Prefer structured JSON; also accept a Format B blob in content/raw.
        raw_text = str(payload.get("format_b") or payload.get("raw") or "").strip()
        if raw_text and "本章词表" in raw_text:
            data = _parse_format_b_text(raw_text)
        else:
            data = dict(payload)
    else:
        return None
    if data is None:
        return None

    title = str(data.get("chapter_title") or "").strip()[:80]
    synopsis = str(data.get("story_synopsis") or "").strip()[:800]
    highlight = str(data.get("highlight") or "").strip()[:200]
    cliffhanger = str(data.get("cliffhanger") or data.get("悬念") or "").strip()[:400]
    content = str(data.get("content") or "").strip()
    gap_report = str(data.get("gap_report") or "").strip()[:400]
    by_lemma = {
        str(t.get("word") or "").strip().lower(): t for t in target_words if t.get("word")
    }
    vocab_raw = data.get("vocab_list")
    vocab_list: list[dict[str, Any]] = []
    if isinstance(vocab_raw, list):
        for item in vocab_raw:
            if not isinstance(item, dict):
                continue
            lemma = str(item.get("word") or "").strip().lower()
            core = by_lemma.get(lemma, {}).get("core_senses")
            core_list = (
                [s for s in core if isinstance(s, dict)] if isinstance(core, list) else None
            )
            norm = _normalize_vocab_item(
                item,
                core_senses=core_list,
                context=content,
            )
            if norm:
                vocab_list.append(norm)
    if not vocab_list:
        expo = exposure or {}
        vocab_list = []
        for t in target_words:
            w = t["word"]
            vocab_list.append(
                {
                    "word": w,
                    "pos": t.get("pos") or "",
                    "meaning": t.get("meaning") or "",
                    "chapter_count": 1,
                    "exposure_count": int(expo.get(w, 0)) + 1,
                    "core_senses": t.get("core_senses") or [],
                    "sense_freq_rank": 1,
                }
            )
    content = _strip_inline_glosses(content)
    if not content or len(content) < 40:
        return None
    if not title:
        title = "本章"
    if not cliffhanger:
        cliffhanger = synopsis[:200] if synopsis else content[:80].replace("**", "")
    if not synopsis:
        synopsis = cliffhanger or content[:120].replace("**", "")
    return {
        "chapter_title": title,
        "story_synopsis": synopsis,
        "highlight": highlight or title,
        "content": content[:16000],
        "vocab_list": vocab_list,
        "cliffhanger": cliffhanger,
        "gap_report": gap_report,
    }


def _merge_exposure(
    *,
    exposure: dict[str, int],
    first_seen: dict[str, int],
    used: list[str],
    vocab_list: list[dict[str, Any]],
    chapter_num: int,
) -> tuple[dict[str, int], dict[str, int], list[str]]:
    expo = dict(exposure)
    seen = dict(first_seen)
    used_set = list(used)
    used_lookup = set(used_set)
    for item in vocab_list:
        w = str(item.get("word") or "").strip().lower()
        if not w:
            continue
        try:
            ch_count = max(1, int(item.get("chapter_count") or 1))
        except (TypeError, ValueError):
            ch_count = 1
        # Cap single-chapter appearances at 2 per doc.
        ch_count = min(2, ch_count)
        expo[w] = int(expo.get(w, 0)) + ch_count
        item["exposure_count"] = expo[w]
        item["chapter_count"] = ch_count
        if w not in seen:
            seen[w] = chapter_num
        if w not in used_lookup:
            used_set.append(w)
            used_lookup.add(w)
    return expo, seen, used_set


async def _call_deepseek(
    system: str,
    user_msg: str,
    *,
    temperature: float = 0.7,
    max_tokens: int = 4096,
) -> dict | str:
    llm = resolve_deepseek()
    if not llm.get("key"):
        raise HTTPException(503, "评测服务暂未开通")
    async with httpx.AsyncClient(timeout=180) as client:
        response = await client.post(
            f"{llm['base']}/chat/completions",
            headers={"Authorization": f"Bearer {llm['key']}"},
            json={
                "model": llm["model"],
                "temperature": float(temperature),
                "max_tokens": max(2048, int(max_tokens)),
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": system},
                    {"role": "user", "content": user_msg},
                ],
            },
        )
        response.raise_for_status()
    body = response.json()
    await _record_novel_usage(llm, body)
    choice = (body.get("choices") or [{}])[0]
    finish = str((choice.get("finish_reason") or "")).strip()
    content = (choice.get("message") or {}).get("content") or ""
    if finish == "length":
        log.warning("shared novel deepseek truncated finish_reason=length")
    try:
        return json.loads(content)
    except json.JSONDecodeError:
        return content


async def _record_novel_usage(llm: dict[str, str], body: dict[str, Any]) -> None:
    """把小说生成的 token 写进用量账本（此前完全没记账，成本不可见）。"""
    usage = body.get("usage") or {}
    prompt_tokens = int(usage.get("prompt_tokens") or 0)
    completion_tokens = int(usage.get("completion_tokens") or 0)
    if prompt_tokens <= 0 and completion_tokens <= 0:
        return
    try:
        from app.database import SessionLocal
        from app.services.api_usage import record_usage

        async with SessionLocal() as db:
            await record_usage(
                db,
                user_id=None,
                kind="novel_writing",
                provider="deepseek",
                model=str(llm.get("model") or "deepseek-chat"),
                prompt_tokens=prompt_tokens,
                completion_tokens=completion_tokens,
                api_key=llm.get("key"),
                module="shared_vocab_novel",
                note="shared vocab novel chapter",
            )
    except Exception:  # noqa: BLE001
        log.warning("shared novel usage record failed", exc_info=True)


def _is_quota_error(exc: Exception) -> bool:
    """402 / insufficient balance：充值问题，重试没有意义，直接熔断。"""
    status = getattr(getattr(exc, "response", None), "status_code", None)
    if status == 402:
        return True
    text = str(exc).lower()
    return (
        "402" in text
        or "insufficient balance" in text
        or "insufficient_quota" in text
        or "payment required" in text
    )


def _public_novel(novel: dict[str, Any]) -> dict[str, Any]:
    status = novel.get("status") or store.STATUS_PENDING
    chapter_count = int(novel.get("chapter_count") or 0)
    has_chapters = chapter_count > 0
    catalog_status = status
    if status == store.STATUS_PENDING:
        catalog_status = "generating"
    elif status == store.STATUS_FAILED:
        catalog_status = "failed"
    elif status == store.STATUS_PAUSED:
        catalog_status = "paused"
    elif status == store.STATUS_READY:
        catalog_status = "ready"
    elif status == store.STATUS_GENERATING:
        catalog_status = "generating"
    # ready=has chapters so older App builds can open the reader mid-generation
    # (they gated on ready==true). complete=full plan finished.
    complete = status == store.STATUS_READY and chapter_count >= max(
        int(novel.get("target_chapters") or 0),
        int(novel.get("planned_chapters") or 0),
        1,
    )
    return {
        "novel_id": novel["novel_id"],
        "book_id": novel["book_id"],
        "genre": novel["genre"],
        "status": catalog_status,
        "ready": has_chapters,
        "complete": complete,
        "title": novel.get("title") or "",
        "chapter_count": chapter_count,
        "target_chapters": int(novel.get("target_chapters") or 6),
        "planned_chapters": int(novel.get("planned_chapters") or novel.get("target_chapters") or 6),
        "density_tier": int(novel.get("density_tier") or 3),
        "plot_structure": novel.get("plot_structure") or "常规连载",
        "book_title": novel.get("book_title") or "",
        "provider": novel.get("provider") or "deepseek",
        "error_message": novel.get("error_message") or "",
        # Chapters already written are readable while the worker continues.
        "readable": has_chapters,
    }


def kick_generate(novel_id: str, *, allow_failed: bool = False) -> bool:
    """Schedule background generation if this process is not already running it."""
    if not novel_writing_enabled():
        return False
    nid = (novel_id or "").strip()
    if not nid or nid in _active_workers:
        return False

    async def _run() -> None:
        _active_workers.add(nid)
        try:
            await _generate_novel(nid, allow_failed=allow_failed)
        finally:
            _active_workers.discard(nid)

    try:
        loop = asyncio.get_running_loop()
    except RuntimeError:
        return False
    loop.create_task(_run())
    return True


async def resume_stale_shared_novels(*, force: bool = False) -> int:
    """Reclaim stuck generating/pending novels after API restart or worker death."""
    if not novel_writing_enabled():
        return 0
    global _resume_last_at
    now = time.monotonic()
    if not force and (now - _resume_last_at) < _RESUME_TTL_SEC:
        return 0
    async with _resume_lock:
        now = time.monotonic()
        if not force and (now - _resume_last_at) < _RESUME_TTL_SEC:
            return 0
        novels = store.list_resumable_novels()
        kicked = 0
        for novel in novels:
            nid = str(novel.get("novel_id") or "")
            if not nid:
                continue
            if kick_generate(nid):
                kicked += 1
                log.info(
                    "shared novel resume queued novel=%s book=%s genre=%s ch=%s/%s",
                    nid,
                    novel.get("book_id"),
                    novel.get("genre"),
                    novel.get("chapter_count"),
                    novel.get("target_chapters"),
                )
        _resume_last_at = time.monotonic()
        return kicked


async def _generate_novel(novel_id: str, *, allow_failed: bool = False) -> None:
    if not novel_writing_enabled():
        return
    claimed = store.claim_for_generation(novel_id, allow_failed=allow_failed)
    if claimed is None:
        return
    try:
        async with _slots:
            book = load_book_json(claimed["book_id"])
            words = _book_words(book)
            if not words:
                store.mark_failed(novel_id, "词书没有可用单词")
                return
            book_title = (
                claimed.get("book_title")
                or str(book.get("title") or claimed["book_id"])
            )
            total = max(
                int(claimed.get("target_chapters") or 6),
                int(claimed.get("planned_chapters") or 0),
                1,
            )
            start_num = max(1, int(claimed.get("chapter_count") or 0) + 1)
            if start_num > total:
                store.mark_ready(novel_id)
                return
            density_tier = int(claimed.get("density_tier") or 3)
            plan = resolve_density_plan(
                len(words), density_tier=density_tier
            )
            per_chapter = int(plan["words_per_chapter"])
            recur_limit = int(
                plan.get("recurrence_slots")
                or max(0, CHAPTER_LEMMA_CAPACITY - per_chapter)
            )
            new_range = tuple(
                plan.get("new_words_range") or (per_chapter, per_chapter)
            )
            body_chars = tuple(plan.get("body_chars") or (2400, 3200))
            lemma_capacity = int(
                plan.get("chapter_lemma_capacity") or CHAPTER_LEMMA_CAPACITY
            )
            exposure_target = int(
                plan.get("min_exposure_target") or MIN_EXPOSURE_TARGET
            )
            plot_structure = claimed.get("plot_structure") or default_plot_structure(
                claimed["genre"]
            )
            known = {
                str(w).strip().lower()
                for w in (claimed.get("known_words") or [])
                if str(w).strip()
            }
            used: list[str] = list(claimed.get("used_vocab") or [])
            exposure: dict[str, int] = dict(claimed.get("exposure") or {})
            first_seen: dict[str, int] = dict(claimed.get("first_seen") or {})
            last_synopsis = claimed.get("last_synopsis") or ""
            last_cliffhanger = claimed.get("last_cliffhanger") or ""

            for chapter_num in range(start_num, total + 1):
                store.touch_generating(novel_id)
                used_set = set(used)
                targets, gap = _slice_new_targets(
                    words,
                    used=used_set,
                    known=known,
                    per_chapter=per_chapter,
                )
                recurrence = _recurrence_candidates(
                    chapter_num=chapter_num,
                    exposure=exposure,
                    first_seen=first_seen,
                    known=known,
                    limit=max(20, recur_limit),
                    min_exposure=exposure_target,
                )
                known_hint = _allow_known_this_chapter(chapter_num, known)
                if not targets and not recurrence:
                    # Vocab exhausted — finish whatever chapters we already have.
                    if chapter_num > 1:
                        store.mark_ready(novel_id)
                        return
                    store.mark_failed(novel_id, "无法分配目标词")
                    return
                system = build_chapter_system(
                    genre=claimed["genre"],
                    genre_hook=genre_hook(claimed["genre"]),
                    density_tier=density_tier,
                    plot_structure=plot_structure,
                    chapter_num_hint=chapter_num,
                    new_words_range=new_range,  # type: ignore[arg-type]
                    body_chars=body_chars,  # type: ignore[arg-type]
                    lemma_capacity=lemma_capacity,
                    tier_label=str(plan.get("tier_label") or ""),
                )
                user_msg = build_chapter_user(
                    book_title=book_title,
                    chapter_num=chapter_num,
                    total_chapters=total,
                    target_words=targets,
                    used_vocab=used,
                    last_synopsis=last_synopsis,
                    density_tier=density_tier,
                    known_words=list(known)[:80],
                    exposure=exposure,
                    recurrence_words=recurrence,
                    last_cliffhanger=last_cliffhanger,
                    start_chapter=start_num,
                    output_chapters=total - start_num + 1,
                    new_words_range=new_range,  # type: ignore[arg-type]
                    body_chars=body_chars,  # type: ignore[arg-type]
                    lemma_capacity=lemma_capacity,
                    min_exposure=exposure_target,
                )
                if gap > 0:
                    user_msg += f"\n词表缺口：本轮新词不足 {gap} 个，请按档位下限出量并在 gap_report 说明。"
                if known_hint:
                    user_msg += f"\n本章可点到的熟词（≤1）：{', '.join(known_hint)}"

                payload = None
                validation: dict[str, Any] = {}
                last_err = ""
                max_attempts = 2
                for attempt in range(max_attempts):
                    store.touch_generating(novel_id)
                    # Dense chapters (~100 lemmas) need a higher token budget;
                    # later retries lower temperature for stabler JSON.
                    temp = 0.55 if attempt == 0 else max(0.2, 0.7 - 0.1 * attempt)
                    try:
                        raw = await _call_deepseek(
                            system,
                            user_msg,
                            temperature=temp,
                            max_tokens=4096,
                        )
                    except Exception as exc:  # noqa: BLE001
                        last_err = str(exc)
                        log.warning(
                            "shared novel deepseek fail novel=%s ch=%s: %s",
                            novel_id,
                            chapter_num,
                            exc,
                        )
                        if _is_quota_error(exc):
                            # 额度不足：不再重试，暂停等人处理，避免充值后继续烧。
                            store.mark_paused(
                                novel_id,
                                f"模型额度不足，已自动暂停：{last_err}"[:300],
                            )
                            log.error(
                                "shared novel paused on quota novel=%s ch=%s",
                                novel_id,
                                chapter_num,
                            )
                            return
                        await asyncio.sleep(0.8 * (attempt + 1))
                        continue
                    normalized = _normalize_payload(
                        raw, targets, exposure=exposure
                    )
                    if normalized is None:
                        last_err = "模型输出无效"
                        user_msg += (
                            "\n上次输出不是合法 JSON 或缺少 content。"
                            "请只输出一个完整 JSON 对象，字段齐全，"
                            "content 不少于 1200 字，vocab_list 覆盖本轮新词与应复现词。"
                        )
                        await asyncio.sleep(0.4 * (attempt + 1))
                        continue
                    target_lemmas = [t["word"] for t in targets]
                    allow_used = used + [r["word"] for r in recurrence] + known_hint
                    validation = validate_chapter(
                        content=normalized["content"],
                        target_words=target_lemmas,
                        used_vocab=allow_used,
                        vocab_list=None,
                    )
                    missing = _missing_target_lemmas(
                        normalized["content"], targets
                    )
                    ok = bool(validation.get("passed")) and not missing
                    if missing:
                        validation = {
                            **validation,
                            "passed": False,
                            "missing_targets": missing,
                        }
                        last_err = f"缺词未植入: {', '.join(missing[:8])}"
                        user_msg += (
                            "\n以下新词必须用英文直接替换中文位置写入正文（不要加中文释义）："
                            + ", ".join(missing)
                            + "。"
                        )
                    if ok or attempt == max_attempts - 1:
                        payload = normalized
                        if not ok:
                            log.info(
                                "shared novel soft-accept novel=%s ch=%s val=%s",
                                novel_id,
                                chapter_num,
                                validation,
                            )
                        break
                    last_err = last_err or "词汇校验未通过"
                    user_msg += (
                        "\n请确保本轮新词均以英文形式出现在正文中（替换原中文位置，"
                        "正文不要写释义），且不要引入未授权英文生词。"
                    )
                if payload is None:
                    store.mark_failed(
                        novel_id,
                        f"第{chapter_num}章生成失败：{last_err or '未知错误'}",
                    )
                    return
                if gap > 0 and not payload.get("gap_report"):
                    payload["gap_report"] = f"词表不足，缺口约 {gap} 个新词"
                if payload.get("gap_report"):
                    validation = {
                        **validation,
                        "gap_report": payload["gap_report"],
                    }

                exposure, first_seen, used = _merge_exposure(
                    exposure=exposure,
                    first_seen=first_seen,
                    used=used,
                    vocab_list=payload["vocab_list"],
                    chapter_num=chapter_num,
                )
                last_synopsis = payload["story_synopsis"]
                last_cliffhanger = payload.get("cliffhanger") or last_synopsis
                store.save_chapter(
                    novel_id=novel_id,
                    chapter_num=chapter_num,
                    chapter_title=payload["chapter_title"],
                    highlight=payload.get("highlight") or "",
                    story_synopsis=payload["story_synopsis"],
                    content=payload["content"],
                    vocab_list=payload["vocab_list"],
                    target_words=targets,
                    validation=validation if isinstance(validation, dict) else {},
                    used_vocab=used,
                    exposure=exposure,
                    first_seen=first_seen,
                    cliffhanger=last_cliffhanger,
                )
            store.mark_ready(novel_id)
    except FileNotFoundError:
        store.mark_failed(novel_id, "词书不存在")
    except Exception as exc:  # noqa: BLE001
        log.exception("shared novel worker failed novel=%s", novel_id)
        store.mark_failed(novel_id, str(exc)[:400])


@router.get("/shared-novels/genres")
async def list_genres(user: User = Depends(get_current_user)) -> dict:
    _ = user
    return {
        "genres": GENRES,
        "plot_structures": list(PLOT_STRUCTURE_IDS),
        "density_tiers": [
            {
                "tier": t,
                "label": meta["label"],
                "new_words": list(meta["new_words"]),
                "body_chars": list(meta["body_chars"]),
            }
            for t, meta in sorted(DENSITY_TIERS.items())
        ],
    }


@router.get("/shared-novels")
async def catalog_for_book(
    book_id: str,
    user: User = Depends(get_current_user),
) -> dict:
    _ = user
    bid = (book_id or "").strip()
    if not bid:
        raise HTTPException(422, "需要 book_id")
    # Polling clients heal stuck workers after API restarts.
    await resume_stale_shared_novels()
    existing = {n["genre"]: n for n in store.list_novels_for_book(bid)}
    items: list[dict[str, Any]] = []
    for g in GENRES:
        gid = g["id"]
        novel = existing.get(gid)
        if novel is None:
            items.append(
                {
                    "genre": gid,
                    "label": g["label"],
                    "hook": g["hook"],
                    "status": "missing",
                    "ready": False,
                    "novel_id": None,
                    "chapter_count": 0,
                    "title": "",
                }
            )
        else:
            pub = _public_novel(novel)
            items.append(
                {
                    "genre": gid,
                    "label": g["label"],
                    "hook": g["hook"],
                    "status": pub["status"],
                    "ready": pub["ready"],
                    "novel_id": pub["novel_id"],
                    "chapter_count": pub["chapter_count"],
                    "title": pub["title"],
                    "density_tier": pub.get("density_tier"),
                    "plot_structure": pub.get("plot_structure"),
                    "planned_chapters": pub.get("planned_chapters"),
                    "target_chapters": pub.get("target_chapters"),
                    "readable": pub.get("readable") is True,
                    "error_message": pub.get("error_message") or "",
                }
            )
    return {"book_id": bid, "items": items}


@router.post("/shared-novels/enqueue")
async def enqueue_shared_novels(
    body: EnqueueBody,
    background: BackgroundTasks,  # kept for FastAPI DI compatibility
    user: User = Depends(get_current_user),
) -> dict:
    _ = background
    if not novel_writing_enabled():
        raise HTTPException(503, DISABLED_DETAIL)
    bid = body.book_id.strip()
    if not bid:
        raise HTTPException(422, "需要 book_id")
    genres = []
    for g in body.genres:
        name = (g or "").strip()
        if not name:
            continue
        if name not in GENRE_IDS:
            raise HTTPException(422, f"不支持的题材: {name}")
        if name not in genres:
            genres.append(name)
    if not genres:
        raise HTTPException(422, "请至少选择一个题材")

    try:
        book = load_book_json(bid)
    except FileNotFoundError as exc:
        raise HTTPException(404, f"词书不存在: {bid}") from exc
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc

    book_title = str(book.get("title") or bid).strip()
    words = _book_words(book)
    plan = resolve_density_plan(
        len(words),
        daily_chapters=body.daily_chapters or 10,
        target_days=body.target_days,
        density_tier=body.density_tier,
    )
    # Backend generates the full one-pass plan; readers consume ~10 chapters/day.
    full_target = int(plan["planned_chapters"])
    if body.target_chapters is not None and body.target_chapters > 0:
        full_target = max(1, int(body.target_chapters))
    if full_target > LONG_RUN_CHAPTER_LIMIT and not body.confirm_long_run:
        raise HTTPException(
            422,
            f"计划生成 {full_target} 章，超过单本上限 {LONG_RUN_CHAPTER_LIMIT} 章；"
            "确认要一次跑完请传 confirm_long_run=true",
        )
    known_words = [
        re.sub(r"[^a-z'-]+", "", str(w).strip().lower())
        for w in body.known_words
        if str(w).strip()
    ]
    known_words = [w for w in known_words if len(w) >= 2]

    structure_override = (body.plot_structure or "").strip()
    if structure_override and structure_override not in PLOT_STRUCTURE_IDS:
        raise HTTPException(422, f"不支持的剧情结构: {structure_override}")

    results: list[dict[str, Any]] = []
    for genre in genres:
        structure = structure_override or default_plot_structure(genre)
        novel, created = store.enqueue_novel(
            book_id=bid,
            genre=genre,
            book_title=book_title,
            created_by_user_id=user.id,
            target_chapters=full_target,
            planned_chapters=plan["planned_chapters"],
            density_tier=plan["density_tier"],
            plot_structure=structure,
            known_words=known_words,
        )
        # 用户显式入队 = 允许拉起此前失败/暂停的书。
        store.reopen_for_user(novel["novel_id"])
        novel = store.get_novel_by_id(novel["novel_id"]) or novel
        # Align/correct goal (incl. shrink inflated 10× plans) and reopen if short.
        novel = store.expand_target_if_needed(
            novel["novel_id"],
            target_chapters=full_target,
            planned_chapters=plan["planned_chapters"],
            allow_shrink=True,
        ) or novel
        pub = _public_novel(novel)
        pub["enqueued"] = created and novel["status"] in {
            store.STATUS_PENDING,
            store.STATUS_GENERATING,
        }
        pub["skipped"] = (
            not created
            and novel["status"] == store.STATUS_READY
            and int(novel.get("chapter_count") or 0)
            >= max(
                int(novel.get("target_chapters") or 0),
                int(novel.get("planned_chapters") or 0),
                1,
            )
        )
        pub["density_plan"] = {
            "density_tier": plan["density_tier"],
            "words_per_chapter": plan["words_per_chapter"],
            "planned_chapters": plan["planned_chapters"],
            "batch_chapters": full_target,
            "target_days": plan["target_days"],
            "daily_chapters": plan["daily_chapters"],
        }
        results.append(pub)
        goal = max(
            int(novel.get("target_chapters") or 6),
            int(novel.get("planned_chapters") or 0),
            1,
        )
        need_worker = int(novel.get("chapter_count") or 0) < goal and novel[
            "status"
        ] in {
            store.STATUS_PENDING,
            store.STATUS_FAILED,
            store.STATUS_GENERATING,
            store.STATUS_PAUSED,
        }
        if need_worker:
            kick_generate(novel["novel_id"], allow_failed=True)

    return {"book_id": bid, "items": results}


@router.get("/shared-novels/{book_id}/{genre}")
async def get_shared_novel(
    book_id: str,
    genre: str,
    user: User = Depends(get_current_user),
) -> dict:
    _ = user
    bid = unquote(book_id).strip()
    g = unquote(genre).strip()
    novel = await asyncio.to_thread(store.get_novel, bid, g)
    if novel is None:
        raise HTTPException(404, "该题材小说尚未生成")
    pub = _public_novel(novel)
    chapters = await asyncio.to_thread(
        store.list_chapter_summaries, novel["novel_id"]
    )
    return {**pub, "chapters": chapters}


@router.get("/shared-novels/{book_id}/{genre}/chapters/{chapter_num}")
async def get_shared_chapter(
    book_id: str,
    genre: str,
    chapter_num: int,
    user: User = Depends(get_current_user),
) -> dict:
    _ = user
    if chapter_num < 1:
        raise HTTPException(422, "chapter_num 无效")
    bid = unquote(book_id).strip()
    g = unquote(genre).strip()
    novel = await asyncio.to_thread(store.get_novel, bid, g)
    if novel is None:
        raise HTTPException(404, "该题材小说尚未生成")
    if novel["status"] != store.STATUS_READY and novel["chapter_count"] < chapter_num:
        raise HTTPException(404, "章节尚未就绪")
    chapter = await asyncio.to_thread(
        store.get_chapter, novel["novel_id"], chapter_num
    )
    if chapter is None:
        raise HTTPException(404, "章节不存在")
    return {
        "novel_id": novel["novel_id"],
        "book_id": bid,
        "genre": g,
        "story_title": novel.get("title") or "",
        "chapter_id": chapter["chapter_id"],
        "chapter_num": chapter["chapter_num"],
        "chapter_title": chapter["chapter_title"],
        "highlight": chapter.get("highlight") or "",
        "cliffhanger": chapter.get("cliffhanger") or "",
        "story_synopsis": chapter.get("story_synopsis") or "",
        "content": chapter["content"],
        "vocab_list": chapter.get("vocab_list") or [],
        "target_words": chapter.get("target_words") or [],
        "validation": chapter.get("validation") or {},
        "density_tier": novel.get("density_tier"),
        "plot_structure": novel.get("plot_structure"),
    }


@router.get("/shared-novels/{book_id}/{genre}/lemmas/{lemma}")
async def get_shared_lemma_occurrences(
    book_id: str,
    genre: str,
    lemma: str,
    user: User = Depends(get_current_user),
) -> dict:
    """Word-card payload: how many times / where this lemma appears in the novel."""
    _ = user
    bid = unquote(book_id).strip()
    g = unquote(genre).strip()
    word = unquote(lemma).strip()
    novel = await asyncio.to_thread(store.get_novel, bid, g)
    if novel is None:
        raise HTTPException(404, "该题材小说尚未生成")
    payload = await asyncio.to_thread(
        _lemma_occurrences_in_novel,
        novel["novel_id"],
        word,
        exposure=novel.get("exposure") or {},
    )
    return {
        "novel_id": novel["novel_id"],
        "book_id": bid,
        "genre": g,
        "story_title": novel.get("title") or "",
        **payload,
    }
