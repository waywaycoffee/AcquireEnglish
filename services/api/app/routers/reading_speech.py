"""Aliyun Qwen TTS for reading / vocab, cached on ECS under media/reading/tts/."""

from __future__ import annotations

import asyncio
import os
import random
import subprocess
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

from fastapi import APIRouter, BackgroundTasks, Depends, File, Form, HTTPException, Query, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import api_usage as usage_svc
from app.services import reading_speech_cache as rsc
from app.services import reading_tts_queue as rtq
from app.services import reading_voice_settings as rvs
from app.services.reading_aliyun import BILINGUAL_VOICES, VOICES, QwenAudioTts

router = APIRouter(prefix="/reading/speech", tags=["reading-speech"])
voices_router = APIRouter(prefix="/reading", tags=["reading-speech"])

# Published voice catalog for settings + vocab pronunciation.
# CosyVoice bilingual narrators first — richer prosody for reading aloud.
VOICE_LABELS: dict[str, str] = {
    "longanfengyue_v3.1": "龙安风悦 · 3.1 Plus（推荐女声）",
    "longanlingxin_v3.1": "龙安灵心 · 3.1 Plus",
    "longanhuan_v3.1": "龙安欢 · 3.1 Plus",
    "xunanchuan_v3.1": "许南川 · 3.1 Plus（推荐男声）",
    "longanfengyue": "龙安风悦 · 温暖有感染力（推荐女声）",
    "longanhuan_v3.6": "龙安欢 · 元气感染力",
    "longanxiaoxin": "龙安小昕 · 亲切活泼",
    "longanlingxi": "龙安灵希 · 甜美轻快",
    "longze_v3.1": "龙泽 · 磁性有感情（推荐男声）",
    "longxiaocheng_v3.1": "龙小诚 · 沉稳男声",
    "longshu_v3.1": "龙书 · 朗读书卷感",
    "libai_v3.1": "李白 · 文气旁白",
    "longanyang_v3.1": "龙安洋 · 中英双语",
    "longsanshu_v3.1": "龙三叔 · 中英双语",
    "longanlufeng": "龙安鲁风 · 中英双语",
    "qwen-audio-3.0-tts-flash-loongolivialin": "Olivia Lin · 英音女声",
    "qwen-audio-3.0-tts-flash-loonglunawang": "Luna Wang · 英音女声",
    "qwen-audio-3.0-tts-flash-loongnorahu": "Nora Hu · 英音女声",
    "qwen-audio-3.0-tts-flash-loongivyhu": "Ivy Hu · 英音女声",
    "qwen-audio-3.0-tts-flash-loongadriangao": "Adrian Gao · 英音男声",
    "qwen-audio-3.0-tts-flash-loongalexanderhu": "Alexander Hu · 英音男声",
    "qwen-audio-3.0-tts-flash-loongjameszhao": "James Zhao · 英音男声",
    "qwen-audio-3.0-tts-flash-loongryanma": "Ryan Ma · 英音男声",
}
NAMES = frozenset(VOICE_LABELS)
# Expressive defaults — one emotional female + one emotional male.
# Each long novel keeps a single assigned voice from this pair.
BOOK_FEMALE_VOICE = "longanfengyue"
BOOK_MALE_VOICE = "longze_v3.1"
DEFAULT_VOICE = "longanfengyue_v3.1"
BOOK_VOICE_PAIR: tuple[str, str] = (BOOK_FEMALE_VOICE, BOOK_MALE_VOICE)
VOICE_GENDER: dict[str, str] = {
    "longanfengyue_v3.1": "female",
    "longanlingxin_v3.1": "female",
    "longanhuan_v3.1": "female",
    "xunanchuan_v3.1": "male",
    "longanfengyue": "female",
    "longanhuan_v3.6": "female",
    "longanxiaoxin": "female",
    "longanlingxi": "female",
    "longanlufeng": "male",
    "longanyang_v3.1": "male",
    "longsanshu_v3.1": "male",
    "longze_v3.1": "male",
    "longxiaocheng_v3.1": "male",
    "longshu_v3.1": "male",
    "libai_v3.1": "male",
    "qwen-audio-3.0-tts-flash-loongolivialin": "female",
    "qwen-audio-3.0-tts-flash-loonglunawang": "female",
    "qwen-audio-3.0-tts-flash-loongnorahu": "female",
    "qwen-audio-3.0-tts-flash-loongivyhu": "female",
    "qwen-audio-3.0-tts-flash-loongadriangao": "male",
    "qwen-audio-3.0-tts-flash-loongalexanderhu": "male",
    "qwen-audio-3.0-tts-flash-loongjameszhao": "male",
    "qwen-audio-3.0-tts-flash-loongryanma": "male",
}


class SpeechLookupOut(BaseModel):
    hash: str
    voice: str
    language: str
    audio_url: str
    relative: str
    bytes: int


class Speech(BaseModel):
    text: str = Field(..., min_length=1, max_length=2000)
    voice: str = ""
    language: str = "en"


class SpeechHashIn(BaseModel):
    text: str = Field(..., min_length=1)
    voice: str = ""
    language: str = "en"


class PregenIn(BaseModel):
    doc_id: str = Field(..., min_length=1, max_length=200)
    text: str = Field(..., min_length=1, max_length=200_000)
    voice: str = ""
    page_index: int = 0
    language: str = "en"
    ## Default false: only the 5060 Ti worker claims jobs. Opt in to ECS drain
    ## (DashScope spend on the API box) with READING_ALLOW_ECS_TTS_DRAIN=1.
    process_on_ecs: bool = False


class BookPregenIn(BaseModel):
    doc_id: str = Field(..., min_length=1, max_length=200)
    text: str = Field(..., min_length=1, max_length=600_000)
    voice: str = ""
    language: str = "en"
    ## Default false — prefer RTX 5060 Ti worker. ECS CosyVoice drain is opt-in.
    process_on_ecs: bool = False


def _resolve_voice(raw: str) -> str:
    voice = (raw or "").strip()
    if voice in NAMES or voice in VOICES or voice in BILINGUAL_VOICES:
        return voice
    return DEFAULT_VOICE


def _configured() -> bool:
    return bool((settings.dashscope_api_key or "").strip())


def _ecs_tts_drain_allowed() -> bool:
    """ECS CosyVoice drain is separate from RPC cloud TTS.

    Prefer admin compute-routing (ops console one-click). Until a routing file
    exists, fall back to READING_ALLOW_ECS_TTS_DRAIN=1.
    """
    from app.services.compute_routing import ecs_tts_drain_allowed

    return ecs_tts_drain_allowed()


def _spawn_book_drain(*, doc_id: str, voice: str, user_id: int | None) -> None:
    """Run long-novel CosyVoice fill in a detached process.

    FastAPI BackgroundTasks would block uvicorn graceful shutdown for hours
    while 100+ pages synthesize — keep drain out of the API process.
    """
    api_root = Path(__file__).resolve().parents[2]
    log_path = Path("/tmp") / f"reading_tts_drain_{rtq.doc_segment(doc_id)}_{rsc.voice_segment(voice)}.log"
    cmd = [
        sys.executable,
        "-m",
        "app.services.reading_tts_drain_cli",
        "--doc-id",
        doc_id,
        "--voice",
        voice,
    ]
    if user_id is not None:
        cmd.extend(["--user-id", str(user_id)])
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("a", encoding="utf-8") as log:
        subprocess.Popen(
            cmd,
            cwd=str(api_root),
            stdout=log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            env=os.environ.copy(),
        )


def _active_book_voices() -> list[str]:
    """Admin-selected voices (fallback to built-in emotional pair)."""
    try:
        selected = rvs.active_voices()
    except Exception:  # noqa: BLE001 — never break TTS listing
        selected = []
    cleaned = [v for v in selected if v in NAMES]
    return cleaned or list(BOOK_VOICE_PAIR)


def _active_book_defaults() -> tuple[str, str]:
    try:
        female, male = rvs.book_defaults()
    except Exception:  # noqa: BLE001
        return BOOK_FEMALE_VOICE, BOOK_MALE_VOICE
    active = set(_active_book_voices())
    if female not in active:
        female = next(
            (v for v in active if VOICE_GENDER.get(v) == "female"),
            BOOK_FEMALE_VOICE,
        )
    if male not in active:
        male = next(
            (v for v in active if VOICE_GENDER.get(v) == "male"),
            BOOK_MALE_VOICE,
        )
    return female, male


@voices_router.get("/voices")
async def list_voices() -> dict:
    active = _active_book_voices()
    female, male = _active_book_defaults()
    return {
        "voices": list(VOICE_LABELS.keys()),
        "labels": VOICE_LABELS,
        "gender": VOICE_GENDER,
        "default": female if female in active else (active[0] if active else DEFAULT_VOICE),
        "default_female": female,
        "default_male": male,
        "book_pair": active,
        "active_voices": active,
        "configured": _configured(),
    }


def _book_preferred_voice(preferred: str) -> str:
    """Map any CosyVoice id onto the admin-selected active set."""
    voice = _resolve_voice(preferred)
    active = _active_book_voices()
    female, male = _active_book_defaults()
    if voice in active:
        return voice
    if VOICE_GENDER.get(voice) == "male":
        return male if male in active else active[-1]
    return female if female in active else active[0]


def _assigned_book_voices(doc_id: str, preferred: str) -> list[str]:
    """One voice for this long novel.

    Sticky when jobs or book_jobs already name a non-cancelled voice. If both
    voices exist and one is cancelled, keep the other. If neither exists yet,
    pick once from the active female/male pair (stable per doc_id).
    """
    activity = rtq.book_voice_activity(doc_id)
    active = sorted(v for v, state in activity.items() if state == "active")
    if len(active) == 1:
        return active
    if len(active) > 1:
        pref = _book_preferred_voice(preferred)
        if pref in active:
            return [pref]
        female, male = _active_book_defaults()
        for candidate in (female, male, *active):
            if candidate in active:
                return [candidate]
        return [active[0]]
    if activity:
        cancelled = sorted(v for v, state in activity.items() if state == "cancelled")
        return cancelled[:1] or [_book_preferred_voice(preferred)]
    female, male = _active_book_defaults()
    pair: list[str] = []
    for voice in (female, male, *BOOK_VOICE_PAIR):
        if voice and voice not in pair:
            pair.append(voice)
    if not pair:
        return [_book_preferred_voice(preferred)]
    return [random.Random(doc_id).choice(pair)]


def _page_voice_for_doc(doc_id: str, requested: str) -> str:
    """Page pregen follows an assigned book voice so the other gender is not queued."""
    activity = rtq.book_voice_activity(doc_id)
    active = sorted(v for v, state in activity.items() if state == "active")
    if len(active) == 1:
        return active[0]
    if len(active) > 1:
        if requested in active:
            return requested
        pref = _book_preferred_voice(requested)
        if pref in active:
            return pref
        return active[0]
    return requested

@router.post("")
@router.post("/")
async def speech(
    body: Speech,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    if not _configured():
        raise HTTPException(status_code=503, detail="阿里云配音尚未配置 DASHSCOPE_API_KEY")
    text = rsc.normalize_speech_text(body.text)
    if not text:
        raise HTTPException(status_code=400, detail="empty speech text")
    voice = _resolve_voice(body.voice)
    language = (body.language or "en").strip().lower() or "en"
    hit = rsc.lookup_url(text=text, voice=voice, language=language)
    if hit is not None:
        return {
            "audio_url": hit["audio_url"],
            "voice": voice,
            "provider": "aliyun-cache",
            "hash": hit["hash"],
        }
    from app.services.compute_routing import online_tts_provider

    if online_tts_provider() == "local_gpu":
        # Dynamic replies are not present in the GPU pre-generated book cache.
        # Let the player use its device engine without invoking blocked CosyVoice.
        return {"provider": "device", "voice": voice, "audio_url": "", "fallback": "device_tts"}
    tmp_path: str | None = None
    try:
        with NamedTemporaryFile(suffix=".mp3", delete=False) as tmp:
            tmp_path = tmp.name
        await QwenAudioTts(settings.dashscope_api_key).synthesize(
            text,
            tmp_path,
            voice=voice,
            language=language,
        )
        data = Path(tmp_path).read_bytes()
        saved = rsc.save_bytes(data, text=text, voice=voice, language=language)
        # TTS billed roughly by character; map chars → prompt_tokens for ledger.
        await usage_svc.record_usage(
            db,
            user_id=user.id,
            kind="tts",
            provider="dashscope",
            model=voice or "qwen-tts",
            module="reading_tts",
            prompt_tokens=max(1, len(text)),
            completion_tokens=0,
            api_key=settings.dashscope_api_key,
            key_owner="platform",
            note="reading_speech",
            audio_seconds=max(1.0, len(text.split()) * 0.35),
        )
        return {
            "audio_url": saved["audio_url"],
            "voice": voice,
            "provider": "aliyun-qwen",
            "hash": saved["hash"],
        }
    except Exception as exc:  # noqa: BLE001 — surface provider failures as 502
        raise HTTPException(status_code=502, detail=f"阿里云配音失败：{exc}") from exc
    finally:
        if tmp_path:
            Path(tmp_path).unlink(missing_ok=True)


@router.get("/lookup")
async def lookup_speech(
    text: str = Query(..., min_length=1),
    voice: str = Query(""),
    language: str = Query("en"),
) -> SpeechLookupOut:
    hit = rsc.lookup_url(text=text, voice=voice, language=language)
    if hit is None:
        raise HTTPException(status_code=404, detail="speech not cached")
    return SpeechLookupOut(**hit)


@router.post("/upload")
async def upload_speech(
    file: UploadFile = File(...),
    text: str = Form(...),
    voice: str = Form(""),
    language: str = Form("en"),
) -> dict:
    data = await file.read()
    try:
        return rsc.save_bytes(data, text=text, voice=voice, language=language)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/hash")
async def speech_hash(body: SpeechHashIn) -> dict:
    digest = rsc.speech_hash(body.text, voice=body.voice, language=body.language)
    return {
        "hash": digest,
        "voice": rsc.voice_segment(body.voice),
        "relative": rsc.cache_relative_path(voice=body.voice, digest=digest),
    }


async def _synthesize_and_cache(
    *,
    text: str,
    voice: str,
    language: str,
    user_id: int | None,
) -> dict:
    hit = rsc.lookup_url(text=text, voice=voice, language=language)
    if hit is not None:
        return hit
    tmp_path: str | None = None
    try:
        with NamedTemporaryFile(suffix=".mp3", delete=False) as tmp:
            tmp_path = tmp.name
        await QwenAudioTts(settings.dashscope_api_key).synthesize(
            text,
            tmp_path,
            voice=voice,
            language=language,
        )
        data = Path(tmp_path).read_bytes()
        saved = rsc.save_bytes(data, text=text, voice=voice, language=language)
        if user_id:
            from app.database import SessionLocal

            async with SessionLocal() as db:
                await usage_svc.record_usage(
                    db,
                    user_id=user_id,
                    kind="tts",
                    provider="dashscope",
                    model=voice or "qwen-tts",
                    module="reading_tts_pregen",
                    prompt_tokens=max(1, len(text)),
                    completion_tokens=0,
                    api_key=settings.dashscope_api_key,
                    key_owner="platform",
                    note="reading_speech_pregen",
                    audio_seconds=max(1.0, len(text.split()) * 0.35),
                )
        return saved
    finally:
        if tmp_path:
            Path(tmp_path).unlink(missing_ok=True)


async def process_pregen_job(job_id: str, *, user_id: int | None = None) -> None:
    """ECS fallback filler when the 5060 Ti worker is not claiming jobs."""
    if not _configured() or not _ecs_tts_drain_allowed():
        return
    claimed = rtq.claim_id(job_id, lease_seconds=600)
    if claimed is None:
        return
    lease = claimed.get("lease") or ""
    voice = claimed.get("voice") or DEFAULT_VOICE
    language = "en"
    payload = claimed.get("payload") or {}
    sentences = list(payload.get("sentences") or [])
    try:
        for i, item in enumerate(sentences):
            if not isinstance(item, dict):
                continue
            text = rsc.normalize_speech_text(str(item.get("text") or ""))
            if not text:
                continue
            existing = rsc.lookup_url(text=text, voice=voice, language=language)
            if existing is not None:
                sentences[i] = {
                    "text": text,
                    "hash": existing.get("hash"),
                    "audio_url": existing.get("audio_url"),
                    "ready": True,
                }
                continue
            saved = await _synthesize_and_cache(
                text=text,
                voice=voice,
                language=language,
                user_id=user_id,
            )
            sentences[i] = {
                "text": text,
                "hash": saved.get("hash")
                or rsc.speech_hash(text, voice=voice, language=language),
                "audio_url": saved.get("audio_url"),
                "ready": True,
            }
            rtq.heartbeat(job_id, lease, state="working")
            await asyncio.sleep(0)
        rtq.complete(job_id, lease, payload={"sentences": sentences})
    except Exception as exc:  # noqa: BLE001
        rtq.fail(job_id, lease, str(exc))


async def drain_book_pregen_ecs(
    *,
    doc_id: str,
    voice: str,
    user_id: int | None = None,
) -> None:
    """Serially fill unfinished pages so FastAPI is not flooded with tasks."""
    # Abandoned CosyVoice workers leave pages leased forever; free them first.
    rtq.requeue_stale_working(older_than_seconds=90)
    for job_id in rtq.unfinished_page_job_ids(doc_id=doc_id, voice=voice):
        await process_pregen_job(job_id, user_id=user_id)
        await asyncio.sleep(0)


@router.post("/pregen")
async def enqueue_pregen(
    body: PregenIn,
    background: BackgroundTasks,
    user: User = Depends(get_current_user),
) -> dict:
    """Queue one reading page for background TTS → ECS shared + personal packs."""
    voice = _page_voice_for_doc(body.doc_id.strip(), _resolve_voice(body.voice))
    try:
        job = rtq.enqueue(
            doc_id=body.doc_id.strip(),
            voice=voice,
            page_index=body.page_index,
            text=body.text,
            user_id=user.id,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    pack = rtq.load_shared_pack(
        doc_id=body.doc_id.strip(),
        voice=voice,
        page_index=body.page_index,
    )
    if (
        job.get("state") != "done"
        and body.process_on_ecs
        and _configured()
        and _ecs_tts_drain_allowed()
    ):
        background.add_task(process_pregen_job, job["id"], user_id=user.id)
    return {
        "job": job,
        "pack": pack,
        "voice": voice,
        "message": "queued" if job.get("state") != "done" else "ready",
    }


@router.get("/pregen/{job_id}")
async def pregen_status(
    job_id: str,
    user: User = Depends(get_current_user),
) -> dict:
    del user  # auth gate only
    job = rtq.status(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="job not found")
    pack = rtq.load_shared_pack(
        doc_id=job["doc_id"],
        voice=job["voice"],
        page_index=job["page_index"],
    )
    return {"job": job, "pack": pack}


@router.get("/pack")
async def get_speech_pack(
    doc_id: str = Query(..., min_length=1),
    voice: str = Query(""),
    page_index: int = Query(0),
    user: User = Depends(get_current_user),
) -> dict:
    del user
    voice_id = _resolve_voice(voice)
    pack = rtq.load_shared_pack(
        doc_id=doc_id.strip(),
        voice=voice_id,
        page_index=page_index,
    )
    if pack is None:
        raise HTTPException(status_code=404, detail="pack not ready")
    return pack


def _pair_stats(statuses: list[dict]) -> dict:
    return {
        str(s.get("voice") or ""): {
            "ready": bool(s.get("ready")),
            "percent": int(s.get("percent") or 0),
            "pages_ready": int(s.get("pages_ready") or 0),
            "pages_total": int(s.get("pages_total") or 0),
            "state": s.get("state"),
            "gender": VOICE_GENDER.get(str(s.get("voice") or ""), ""),
        }
        for s in statuses
    }


def _aggregate_book_pair(statuses: list[dict], *, preferred: str) -> dict:
    """Progress for the one voice this long novel kept.

    ``ready`` / percent / pages follow the surviving (non-cancelled) voice.
    A cancelled preferred voice must not hold the gate at 0%.
    """
    if not statuses:
        return {
            "ready": False,
            "state": "missing",
            "percent": 0,
            "pages_total": 0,
            "pages_ready": 0,
            "pages_queued": 0,
            "voice": preferred,
            "voices": [],
            "pair": {},
            "pair_ready": False,
            "long_novel": True,
            "processor": "shared-tts-queue",
        }
    surviving = [s for s in statuses if s.get("state") != "cancelled"]
    if not surviving:
        sample = statuses[0]
        return {
            **sample,
            "ready": False,
            "state": "cancelled",
            "percent": 0,
            "pages_ready": 0,
            "pages_queued": 0,
            "voice": str(sample.get("voice") or preferred),
            "voices": [str(s.get("voice") or "") for s in statuses],
            "pair": _pair_stats(statuses),
            "pair_ready": False,
            "long_novel": True,
            "processor": "shared-tts-queue",
            "book_pair": list(BOOK_VOICE_PAIR),
        }
    chosen = next((s for s in surviving if s.get("voice") == preferred), surviving[0])
    return {
        **chosen,
        "voice": str(chosen.get("voice") or preferred),
        "voices": [str(chosen.get("voice") or "")],
        "pair": _pair_stats(statuses),
        "pages_total": int(chosen.get("pages_total") or 0),
        "pages_ready": int(chosen.get("pages_ready") or 0),
        "percent": int(chosen.get("percent") or 0),
        "ready": bool(chosen.get("ready")),
        "pair_ready": all(bool(s.get("ready")) for s in surviving),
        "state": str(chosen.get("state") or "queued"),
        "long_novel": True,
        "processor": "shared-tts-queue",
        "book_pair": list(BOOK_VOICE_PAIR),
    }


@router.post("/book-pregen")
async def enqueue_book_pregen(
    body: BookPregenIn,
    background: BackgroundTasks,
    user: User = Depends(get_current_user),
) -> dict:
    """Queue an entire long novel for cloud TTS (5060 Ti preferred).

    Each book keeps one assigned voice (female 龙安风悦 or male 龙泽).
    Clients may still pass a preferred voice; it is used only when that
    voice is already the surviving one, or when the book has no assignment yet.
    """
    preferred = _book_preferred_voice(body.voice)
    doc_id = body.doc_id.strip()
    voices = _assigned_book_voices(doc_id, body.voice)
    text = body.text.replace("\r\n", "\n")
    if not rtq.is_long_novel(text):
        # Short articles stay open-immediately; no book gate.
        return {
            "ready": True,
            "state": "skipped",
            "percent": 100,
            "pages_total": 0,
            "pages_ready": 0,
            "long_novel": False,
            "processor": "none",
            "message": "short_article",
            "voice": voices[0] if voices else preferred,
            "voices": voices,
            "book_pair": list(BOOK_VOICE_PAIR),
        }
    statuses: list[dict] = []
    try:
        for voice in voices:
            if rtq.book_voice_activity(doc_id).get(voice) == "cancelled":
                statuses.append(rtq.book_status(doc_id=doc_id, voice=voice))
                continue
            statuses.append(
                rtq.enqueue_book(
                    doc_id=doc_id,
                    voice=voice,
                    text=text,
                    user_id=user.id,
                )
            )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    del background  # book drain is detached; keep signature for FastAPI DI
    if body.process_on_ecs and _configured() and _ecs_tts_drain_allowed():
        for voice in voices:
            status = next((s for s in statuses if s.get("voice") == voice), None)
            if status and not status.get("ready") and status.get("state") != "cancelled":
                _spawn_book_drain(
                    doc_id=doc_id,
                    voice=voice,
                    user_id=user.id,
                )
    aggregated = _aggregate_book_pair(statuses, preferred=preferred)
    return {
        **aggregated,
        "message": "ready" if aggregated.get("ready") else "queued_for_gpu",
    }


@router.get("/book-pregen")
async def book_pregen_status(
    doc_id: str = Query(..., min_length=1),
    voice: str = Query(""),
    user: User = Depends(get_current_user),
) -> dict:
    del user
    preferred = _book_preferred_voice(voice)
    doc = doc_id.strip()
    voices = _assigned_book_voices(doc, voice)
    statuses = [rtq.book_status(doc_id=doc, voice=item) for item in voices]
    return _aggregate_book_pair(statuses, preferred=preferred)


@router.post("/book-pregen/fallback")
async def book_pregen_ecs_fallback(
    body: BookPregenIn,
    background: BackgroundTasks,
    user: User = Depends(get_current_user),
) -> dict:
    """Kick ECS filler for unfinished pages when the 5060 Ti worker is offline."""
    preferred = _book_preferred_voice(body.voice)
    doc_id = body.doc_id.strip()
    voices = _assigned_book_voices(doc_id, body.voice)
    if body.text.strip():
        try:
            for voice in voices:
                if rtq.book_voice_activity(doc_id).get(voice) == "cancelled":
                    continue
                rtq.enqueue_book(
                    doc_id=doc_id,
                    voice=voice,
                    text=body.text,
                    user_id=user.id,
                )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
    if not _ecs_tts_drain_allowed():
        raise HTTPException(
            status_code=403,
            detail=(
                "ECS TTS drain disabled — keep tools/reading/tts_worker.py "
                "running on the 5060 Ti, or flip admin「算力链路」to "
                "全走云端 / tts_batch=dashscope"
            ),
        )
    if not _configured():
        raise HTTPException(status_code=503, detail="阿里云配音尚未配置")
    del background
    kicked = 0
    for voice in voices:
        if rtq.book_voice_activity(doc_id).get(voice) == "cancelled":
            continue
        job_ids = rtq.unfinished_page_job_ids(doc_id=doc_id, voice=voice)
        kicked += len(job_ids)
        # Detached serial drainer per voice — avoid flooding CosyVoice / hanging uvicorn.
        _spawn_book_drain(
            doc_id=doc_id,
            voice=voice,
            user_id=user.id,
        )
    statuses = [rtq.book_status(doc_id=doc_id, voice=item) for item in voices]
    aggregated = _aggregate_book_pair(statuses, preferred=preferred)
    return {
        **aggregated,
        "fallback": "ecs",
        "kicked": kicked,
        "message": "ecs_fallback_started",
    }
