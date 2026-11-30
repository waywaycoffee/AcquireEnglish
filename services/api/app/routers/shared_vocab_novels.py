"""Shared vocab novels: book×genre once, DeepSeek Template-6, all users can read."""

from __future__ import annotations

import asyncio
import json
import logging
import re
from typing import Any
from urllib.parse import unquote

import httpx
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services import shared_vocab_novel_store as store
from app.services.llm_env import resolve_deepseek
from app.services.serial_chapter_validator import validate_chapter
from app.services.syllabus_books import load_book_json
from app.services.vocab_novel_prompts import (
    GENRE_IDS,
    GENRES,
    build_chapter_system,
    build_chapter_user,
    genre_hook,
)

router = APIRouter(prefix="/learning", tags=["learning"])
log = logging.getLogger(__name__)
_slots = asyncio.Semaphore(2)
_DEFAULT_CHAPTERS = 6
_WORDS_PER_CHAPTER = 8


class EnqueueBody(BaseModel):
    book_id: str = Field(..., min_length=1, max_length=128)
    genres: list[str] = Field(default_factory=list, max_length=40)
    target_chapters: int | None = Field(default=None, ge=1, le=12)


def _book_words(book: dict) -> list[dict[str, str]]:
    raw = book.get("words")
    if not isinstance(raw, list):
        return []
    out: list[dict[str, str]] = []
    seen: set[str] = set()
    for item in raw:
        if isinstance(item, dict):
            w = str(item.get("word") or "").strip().lower()
            gloss = str(item.get("gloss") or item.get("meaning") or "").strip()
        elif isinstance(item, str):
            w = item.strip().lower()
            gloss = ""
        else:
            continue
        w = re.sub(r"[^a-z'-]+", "", w)
        if len(w) < 2 or w in seen:
            continue
        seen.add(w)
        out.append({"word": w, "meaning": gloss[:120]})
    return out


def _slice_targets(
    words: list[dict[str, str]],
    *,
    chapter_num: int,
    per_chapter: int = _WORDS_PER_CHAPTER,
) -> list[dict[str, str]]:
    if not words:
        return []
    start = ((chapter_num - 1) * per_chapter) % len(words)
    picked: list[dict[str, str]] = []
    seen: set[str] = set()
    i = start
    while len(picked) < per_chapter and len(seen) < len(words):
        item = words[i % len(words)]
        i += 1
        if item["word"] in seen:
            continue
        seen.add(item["word"])
        picked.append(item)
    return picked


def _normalize_payload(
    payload: object, target_words: list[dict[str, str]]
) -> dict[str, Any] | None:
    if not isinstance(payload, dict):
        return None
    title = str(payload.get("chapter_title") or "").strip()[:80]
    synopsis = str(payload.get("story_synopsis") or "").strip()[:800]
    highlight = str(payload.get("highlight") or "").strip()[:200]
    content = str(payload.get("content") or "").strip()
    vocab_raw = payload.get("vocab_list")
    vocab_list: list[dict[str, str]] = []
    if isinstance(vocab_raw, list):
        for item in vocab_raw:
            if not isinstance(item, dict):
                continue
            w = str(item.get("word") or "").strip().lower()
            meaning = str(
                item.get("meaning") or item.get("gloss") or ""
            ).strip()
            if w:
                vocab_list.append({"word": w, "meaning": meaning[:120]})
    if not vocab_list:
        vocab_list = [
            {"word": t["word"], "meaning": t.get("meaning") or ""}
            for t in target_words
        ]
    if not content or len(content) < 40:
        return None
    if not title:
        title = "本章"
    if not synopsis:
        synopsis = content[:120].replace("**", "")
    return {
        "chapter_title": title,
        "story_synopsis": synopsis,
        "highlight": highlight or title,
        "content": content[:16000],
        "vocab_list": vocab_list,
    }


async def _call_deepseek(system: str, user_msg: str) -> dict:
    llm = resolve_deepseek()
    if not llm.get("key"):
        raise HTTPException(503, "评测服务暂未开通")
    async with httpx.AsyncClient(timeout=90) as client:
        response = await client.post(
            f"{llm['base']}/chat/completions",
            headers={"Authorization": f"Bearer {llm['key']}"},
            json={
                "model": llm["model"],
                "temperature": 0.7,
                "max_tokens": 2800,
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": system},
                    {"role": "user", "content": user_msg},
                ],
            },
        )
        response.raise_for_status()
    content = response.json()["choices"][0]["message"]["content"]
    return json.loads(content)


def _public_novel(novel: dict[str, Any]) -> dict[str, Any]:
    status = novel.get("status") or store.STATUS_PENDING
    catalog_status = status
    if status == store.STATUS_PENDING:
        catalog_status = "generating"
    elif status == store.STATUS_FAILED:
        catalog_status = "failed"
    elif status == store.STATUS_READY:
        catalog_status = "ready"
    elif status == store.STATUS_GENERATING:
        catalog_status = "generating"
    return {
        "novel_id": novel["novel_id"],
        "book_id": novel["book_id"],
        "genre": novel["genre"],
        "status": catalog_status,
        "ready": status == store.STATUS_READY,
        "title": novel.get("title") or "",
        "chapter_count": int(novel.get("chapter_count") or 0),
        "target_chapters": int(novel.get("target_chapters") or _DEFAULT_CHAPTERS),
        "book_title": novel.get("book_title") or "",
        "provider": novel.get("provider") or "deepseek",
        "error_message": novel.get("error_message") or "",
    }


async def _generate_novel(novel_id: str) -> None:
    claimed = store.claim_for_generation(novel_id)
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
            total = int(claimed.get("target_chapters") or _DEFAULT_CHAPTERS)
            used: list[str] = list(claimed.get("used_vocab") or [])
            last_synopsis = claimed.get("last_synopsis") or ""
            system = build_chapter_system(
                genre=claimed["genre"],
                genre_hook=genre_hook(claimed["genre"]),
            )
            for chapter_num in range(1, total + 1):
                targets = _slice_targets(words, chapter_num=chapter_num)
                if not targets:
                    store.mark_failed(novel_id, "无法分配目标词")
                    return
                user_msg = build_chapter_user(
                    book_title=book_title,
                    chapter_num=chapter_num,
                    total_chapters=total,
                    target_words=targets,
                    used_vocab=used,
                    last_synopsis=last_synopsis,
                )
                payload = None
                validation: dict[str, Any] = {}
                last_err = ""
                for attempt in range(3):
                    try:
                        raw = await _call_deepseek(system, user_msg)
                    except Exception as exc:  # noqa: BLE001
                        last_err = str(exc)
                        log.warning(
                            "shared novel deepseek fail novel=%s ch=%s: %s",
                            novel_id,
                            chapter_num,
                            exc,
                        )
                        await asyncio.sleep(0.6 * (attempt + 1))
                        continue
                    normalized = _normalize_payload(raw, targets)
                    if normalized is None:
                        last_err = "模型输出无效"
                        continue
                    target_lemmas = [t["word"] for t in targets]
                    validation = validate_chapter(
                        content=normalized["content"],
                        target_words=target_lemmas,
                        used_vocab=used,
                        vocab_list=normalized.get("vocab_list"),
                    )
                    ok = bool(validation.get("passed"))
                    if ok or attempt == 2:
                        payload = normalized
                        if not ok:
                            log.info(
                                "shared novel soft-accept novel=%s ch=%s val=%s",
                                novel_id,
                                chapter_num,
                                validation,
                            )
                        break
                    last_err = "词汇校验未通过"
                    user_msg += (
                        "\n请确保每个 target_word 至少出现两次，"
                        "且不要引入未授权英文生词。"
                    )
                if payload is None:
                    store.mark_failed(
                        novel_id,
                        f"第{chapter_num}章生成失败：{last_err or '未知错误'}",
                    )
                    return
                for t in targets:
                    w = t["word"]
                    if w not in used:
                        used.append(w)
                last_synopsis = payload["story_synopsis"]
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
    return {"genres": GENRES}


@router.get("/shared-novels")
async def catalog_for_book(
    book_id: str,
    user: User = Depends(get_current_user),
) -> dict:
    _ = user
    bid = (book_id or "").strip()
    if not bid:
        raise HTTPException(422, "需要 book_id")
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
                    "error_message": pub.get("error_message") or "",
                }
            )
    return {"book_id": bid, "items": items}


@router.post("/shared-novels/enqueue")
async def enqueue_shared_novels(
    body: EnqueueBody,
    background: BackgroundTasks,
    user: User = Depends(get_current_user),
) -> dict:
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
    target_chapters = body.target_chapters or _DEFAULT_CHAPTERS
    results: list[dict[str, Any]] = []
    for genre in genres:
        novel, created = store.enqueue_novel(
            book_id=bid,
            genre=genre,
            book_title=book_title,
            created_by_user_id=user.id,
            target_chapters=target_chapters,
        )
        pub = _public_novel(novel)
        pub["enqueued"] = created and novel["status"] in {
            store.STATUS_PENDING,
            store.STATUS_GENERATING,
        }
        pub["skipped"] = not created and novel["status"] == store.STATUS_READY
        results.append(pub)
        if novel["status"] == store.STATUS_PENDING:
            background.add_task(_generate_novel, novel["novel_id"])
        elif novel["status"] == store.STATUS_FAILED and created:
            background.add_task(_generate_novel, novel["novel_id"])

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
    novel = store.get_novel(bid, g)
    if novel is None:
        raise HTTPException(404, "该题材小说尚未生成")
    pub = _public_novel(novel)
    chapters = store.list_chapter_summaries(novel["novel_id"])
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
    novel = store.get_novel(bid, g)
    if novel is None:
        raise HTTPException(404, "该题材小说尚未生成")
    if novel["status"] != store.STATUS_READY and novel["chapter_count"] < chapter_num:
        raise HTTPException(404, "章节尚未就绪")
    chapter = store.get_chapter(novel["novel_id"], chapter_num)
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
        "story_synopsis": chapter.get("story_synopsis") or "",
        "content": chapter["content"],
        "vocab_list": chapter.get("vocab_list") or [],
        "target_words": chapter.get("target_words") or [],
        "validation": chapter.get("validation") or {},
    }
