"""词书固定单词 · 连载漫剧章节生成 (MVP).

Uses existing syllabus JSON books — no parallel ik_wordbook MySQL.
Keeps POST /api/learning/story-from-words untouched for today-story / DH.
"""

from __future__ import annotations

import asyncio
import json
import logging
import re
from datetime import date, datetime, timezone
from typing import Any

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from app.deps import get_current_user
from app.models import User
from app.services import serial_chapter_store as store
from app.services.curriculum_vocab import get_index
from app.services.llm_env import resolve_deepseek
from app.services.serial_chapter_validator import validate_chapter
from app.services.syllabus_books import load_book_json

router = APIRouter(prefix="/learning", tags=["learning"])
log = logging.getLogger(__name__)
_slots = asyncio.Semaphore(2)
_MAX_RETRIES = 2

_PROMPT = """# 角色
你是 K12 英语连载漫剧小说编剧，为「爱快英语」生成章节故事。

# 输入参数
- level：{level}
- chapter_num：第 {chapter_num} 章
- story_id：{story_id}
- characters：{characters}
- last_synopsis：{last_synopsis}
- used_vocab：{used_vocab}
- target_words：{target_words}

# 硬性约束
1. 本章只能使用 target_words 中的英文生词；除此之外出现的英文单词，必须来自 used_vocab 或对应学段的已学基础词，禁止引入其他未授权生词。
2. target_words 每个词在本章自然出现 2–3 次，释义只在第一次出现时以「**word** (释义)」形式标注，后续复现不再重复标注。
3. 剧情与上一章 last_synopsis 衔接，保持 characters 人设一致；本章完成一个独立小事件，同时推进 main_plot。
4. 题材：K12 学段以校园、友情、成长、日常探索为主，不写过度恋爱情节；高中及以上可使用青春校园题材。
5. 正文为中文叙事主线，英文生词嵌入句中；句式难度匹配 level，不使用超纲长难句。
6. 单章篇幅控制在 3–5 分钟阅读量；对话口语化，便于后续 TTS 朗读与数字人配音。
7. 你不得替换、删减 target_words 中的任何单词，也不得自行补充生词。

# 输出格式（JSON，不要多余闲聊）
{{
  "chapter_title": "本章标题",
  "story_synopsis": "本章梗概，供下一章续写",
  "content": "带高亮单词的中文连载正文，生词格式：**word** (释义)",
  "en_script": "对应英文剧本，用于数字人短剧配音",
  "srt_subtitle": [],
  "vocab_list": [{{"word": "word", "meaning": "释义"}}]
}}
"""

_LEVEL_QUOTA: dict[str, tuple[int, int]] = {
    "k12_primary": (3, 5),
    "zhongkao": (5, 8),
    "ket": (6, 8),
    "pet": (6, 8),
    "gaokao": (8, 10),
    "cet4": (8, 10),
    "cet6": (8, 10),
    "ielts": (8, 10),
    "toefl": (8, 10),
}


class SerialChapterBody(BaseModel):
    book_id: str = Field(..., min_length=1, max_length=128)
    learned_words: list[str] = Field(default_factory=list, max_length=8000)
    daily_new_count: int | None = Field(default=None, ge=3, le=10)
    level: str | None = Field(default=None, max_length=32)
    assign_date: str | None = Field(default=None, max_length=16)
    force_regenerate: bool = False


def _today() -> str:
    return datetime.now(timezone.utc).astimezone().date().isoformat()


def _parse_date(raw: str | None) -> str:
    if not raw or not raw.strip():
        return _today()
    text = raw.strip()
    try:
        return date.fromisoformat(text).isoformat()
    except ValueError as exc:
        raise HTTPException(422, "assign_date 格式应为 YYYY-MM-DD") from exc


def _infer_level(book: dict, explicit: str | None) -> str:
    if explicit and explicit.strip():
        key = explicit.strip().lower()
        if key in _LEVEL_QUOTA:
            return key
    exam = str(book.get("examTag") or "").strip().upper()
    bid = str(book.get("id") or "").lower()
    title = str(book.get("title") or "").lower()
    blob = f"{exam} {bid} {title}"
    if any(x in blob for x in ("小学", "PRIMARY", "PEP", "LEVEL2")):
        return "k12_primary"
    if any(x in blob for x in ("中考", "ZK", "JUNIOR")):
        return "zhongkao"
    if "KET" in blob:
        return "ket"
    if "PET" in blob:
        return "pet"
    if any(x in blob for x in ("高考", "GK", "GAOKAO")):
        return "gaokao"
    if "CET-6" in blob or "CET6" in blob or "六级" in blob:
        return "cet6"
    if "CET-4" in blob or "CET4" in blob or "四级" in blob:
        return "cet4"
    if "IELTS" in blob or "雅思" in blob:
        return "ielts"
    if "TOEFL" in blob or "托福" in blob:
        return "toefl"
    if "curriculum" in bid or "k12" in bid:
        return "zhongkao"
    return "zhongkao"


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


def _pick_target_words(
    words: list[dict[str, str]],
    learned: set[str],
    *,
    level: str,
    daily_new_count: int | None,
) -> list[dict[str, str]]:
    lo, hi = _LEVEL_QUOTA.get(level, (5, 8))
    # Client quota wins when provided (clamped 3–10); else use level default hi.
    if daily_new_count is not None:
        n = max(3, min(10, daily_new_count))
    else:
        n = hi
    n = max(1, min(n, hi))  # never exceed level chapter cap
    picked: list[dict[str, str]] = []
    for item in words:
        if item["word"] in learned:
            continue
        picked.append(item)
        if len(picked) >= n:
            break
    return picked


def _normalize_payload(payload: object, target_words: list[dict[str, str]]) -> dict | None:
    if not isinstance(payload, dict):
        return None
    title = str(payload.get("chapter_title") or "").strip()[:80]
    synopsis = str(payload.get("story_synopsis") or "").strip()[:800]
    content = str(payload.get("content") or "").strip()
    en_script = str(payload.get("en_script") or "").strip()
    srt = payload.get("srt_subtitle")
    if srt is None:
        srt = []
    vocab_raw = payload.get("vocab_list")
    vocab_list: list[dict[str, str]] = []
    if isinstance(vocab_raw, list):
        for item in vocab_raw:
            if isinstance(item, dict):
                w = str(item.get("word") or "").strip().lower()
                meaning = str(
                    item.get("meaning") or item.get(w) or item.get("gloss") or ""
                ).strip()
                if w:
                    vocab_list.append({"word": w, "meaning": meaning[:120]})
            elif isinstance(item, str):
                # tolerate {"word": "meaning"} flattened oddly
                pass
    if not vocab_list:
        vocab_list = [
            {"word": t["word"], "meaning": t.get("meaning") or ""} for t in target_words
        ]
    if not content or len(content) < 40:
        return None
    if not title:
        title = "今日漫剧"
    if not synopsis:
        synopsis = content[:120].replace("**", "")
    return {
        "chapter_title": title,
        "story_synopsis": synopsis,
        "content": content[:12000],
        "en_script": en_script[:8000],
        "srt_subtitle": srt,
        "vocab_list": vocab_list,
    }


async def _call_deepseek(system: str, user_msg: str) -> dict:
    llm = resolve_deepseek()
    if not llm.get("key"):
        raise HTTPException(503, "漫剧生成服务暂未开通")
    async with httpx.AsyncClient(timeout=55) as client:
        response = await client.post(
            f"{llm['base']}/chat/completions",
            headers={"Authorization": f"Bearer {llm['key']}"},
            json={
                "model": llm["model"],
                "temperature": 0.65,
                "max_tokens": 2200,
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


def _public_chapter(chapter: dict[str, Any], snapshot: dict[str, Any]) -> dict[str, Any]:
    return {
        "chapter_id": chapter["chapter_id"],
        "story_id": chapter["story_id"],
        "book_id": chapter["book_id"],
        "chapter_num": chapter["chapter_num"],
        "assign_date": chapter["assign_date"],
        "chapter_title": chapter["chapter_title"],
        "story_title": snapshot.get("story_title") or "",
        "story_synopsis": chapter["story_synopsis"],
        "content": chapter["content"],
        "en_script": chapter.get("en_script") or "",
        "srt_subtitle": chapter.get("srt_subtitle") or [],
        "vocab_list": chapter.get("vocab_list") or [],
        "target_words": chapter.get("target_words") or [],
        "validation": chapter.get("validation") or {},
        "level": snapshot.get("level_key") or "zhongkao",
        "cached": True,
    }


@router.get("/serial-chapters/today")
async def get_today_serial_chapter(
    book_id: str,
    assign_date: str | None = None,
    user: User = Depends(get_current_user),
) -> dict:
    bid = (book_id or "").strip()
    if not bid:
        raise HTTPException(422, "需要 book_id")
    day = _parse_date(assign_date)
    chapter = store.get_chapter_for_date(user_id=user.id, book_id=bid, assign_date=day)
    if chapter is None:
        raise HTTPException(404, "今日章节尚未生成")
    snap = store.get_or_create_snapshot(user_id=user.id, book_id=bid)
    return _public_chapter(chapter, snap) | {"cached": True}


@router.post("/serial-chapters")
async def generate_serial_chapter(
    body: SerialChapterBody,
    user: User = Depends(get_current_user),
) -> dict:
    bid = body.book_id.strip()
    day = _parse_date(body.assign_date)

    if not body.force_regenerate:
        existing = store.get_chapter_for_date(
            user_id=user.id, book_id=bid, assign_date=day
        )
        if existing is not None:
            snap = store.get_or_create_snapshot(user_id=user.id, book_id=bid)
            return _public_chapter(existing, snap) | {"cached": True}

    try:
        book = load_book_json(bid)
    except FileNotFoundError as exc:
        raise HTTPException(404, f"词书不存在: {bid}") from exc
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc

    level = _infer_level(book, body.level)
    words = _book_words(book)
    if not words:
        raise HTTPException(422, "词书没有可用单词")

    learned = {
        re.sub(r"[^a-z'-]+", "", (w or "").strip().lower())
        for w in body.learned_words
        if (w or "").strip()
    }
    learned.discard("")

    targets = _pick_target_words(
        words,
        learned,
        level=level,
        daily_new_count=body.daily_new_count,
    )
    if not targets:
        raise HTTPException(422, "词书进度已学完，暂无新词可编入漫剧")

    snap = store.get_or_create_snapshot(
        user_id=user.id,
        book_id=bid,
        level_key=level,
        book_title=str(book.get("title") or bid),
    )
    # Align level on existing snapshot
    snap["level_key"] = level

    # used_vocab = previously learned in story + client learned (cap size for prompt)
    used = list(dict.fromkeys([*(snap.get("used_vocab") or []), *sorted(learned)]))
    used = [w for w in used if w not in {t["word"] for t in targets}][:400]

    idx = get_index()
    if not idx.loaded:
        idx.load_from_csv()

    characters = json.dumps(snap.get("characters") or [], ensure_ascii=False)
    target_blob = json.dumps(targets, ensure_ascii=False)
    system = _PROMPT.format(
        level=level,
        chapter_num=int(snap["chapter_count"]) + 1,
        story_id=snap["story_id"],
        characters=characters,
        last_synopsis=snap.get("last_chapter_synopsis") or "（首章，请开启主线）",
        used_vocab=", ".join(used[:120]) or "(none)",
        target_words=target_blob,
    )
    user_msg = (
        f"main_plot: {snap.get('main_plot') or ''}\n"
        f"story_title: {snap.get('story_title') or ''}\n"
        f"Write chapter {int(snap['chapter_count']) + 1} now."
    )

    if _slots.locked():
        raise HTTPException(429, "漫剧生成服务繁忙，请稍后重试")

    last_validation: dict[str, Any] = {}
    normalized: dict | None = None
    attempts = 0
    try:
        async with _slots:
            for attempt in range(_MAX_RETRIES + 1):
                attempts = attempt + 1
                try:
                    raw = await _call_deepseek(system, user_msg)
                except (httpx.HTTPError, KeyError, IndexError, TypeError, ValueError) as exc:
                    log.warning("serial chapter LLM fail attempt=%s: %s", attempt, exc)
                    if attempt >= _MAX_RETRIES:
                        raise HTTPException(502, "漫剧生成失败，请稍后重试") from exc
                    continue
                normalized = _normalize_payload(raw, targets)
                if not normalized:
                    last_validation = {
                        "passed": False,
                        "missing_target": [t["word"] for t in targets],
                        "out_of_vocab": [],
                        "vocab_mismatch": True,
                    }
                    continue
                last_validation = validate_chapter(
                    content=normalized["content"],
                    target_words=[t["word"] for t in targets],
                    used_vocab=used,
                    vocab_list=normalized.get("vocab_list"),
                    index=idx,
                )
                if last_validation["passed"]:
                    break
                # Nudge retry with missing words
                miss = last_validation.get("missing_target") or []
                out = (last_validation.get("out_of_vocab") or [])[:8]
                user_msg = (
                    f"Rewrite. Must include every target word: "
                    f"{', '.join(t['word'] for t in targets)}. "
                    f"Missing last time: {miss or 'none'}. "
                    f"Remove unauthorized English: {out or 'none'}."
                )
            else:
                # Exhausted retries — still persist if we have content (soft fail)
                if normalized is None:
                    raise HTTPException(502, "漫剧生成校验未通过，请稍后重试")
    except HTTPException:
        raise
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(502, "漫剧生成失败，请稍后重试") from exc

    assert normalized is not None
    chapter = store.save_chapter(
        snapshot=snap,
        assign_date=day,
        chapter_title=normalized["chapter_title"],
        story_synopsis=normalized["story_synopsis"],
        content=normalized["content"],
        en_script=normalized["en_script"],
        srt_subtitle=normalized["srt_subtitle"],
        vocab_list=normalized["vocab_list"],
        target_words=targets,
        validation={**last_validation, "attempts": attempts},
        replace_existing=bool(body.force_regenerate),
    )
    snap_after = store.get_or_create_snapshot(user_id=user.id, book_id=bid)
    out = _public_chapter(chapter, snap_after)
    out["cached"] = False
    out["attempts"] = attempts
    return out
