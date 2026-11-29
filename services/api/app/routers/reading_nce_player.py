"""Sentence-level tap-to-read manifests (EchoFlow / nce-flow style).

Boundary vs tapbooks:
- nce-player = sentence text + timeline / per-sentence OSS audio
- tapbooks   = picture-book pages + wordTimings karaoke captions
               (OCR hotspots optional secondary in the App)
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse

from app.deps import get_current_user
from app.models import User
from app.services import content_media as cm
from app.services import nce_curriculum as nce
from app.services import reading_speech_cache as rsc
from app.services import reading_tts_queue as rtq

router = APIRouter(prefix="/reading/nce-player", tags=["reading-nce-player"])

# Demo lesson voice (matches tools/nce_flow/generate_demo_audio.py + TTS worker).
_DEMO_VOICE = "longanfengyue"

def _candidate_player_roots() -> list[Path]:
    here = Path(__file__).resolve()
    roots: list[Path] = []
    # repo: services/api/app/routers → parents[4] = repo root
    try:
        roots.append(here.parents[4] / "tools" / "nce_flow" / "player")
    except IndexError:
        pass
    # ECS deploy layout
    roots.append(Path("/opt/acquireenglish/tools/nce_flow/player"))
    # Sibling copy next to API tree (rsync-friendly)
    roots.append(here.parents[2] / "nce_flow_player")
    return roots


def _player_root() -> Path:
    for root in _candidate_player_roots():
        if root.is_dir():
            return root
    raise HTTPException(404, "nce-player static files missing on server")


def _demo_sample_path() -> Path | None:
    for root in _candidate_player_roots():
        sample = root / "samples" / "demo-lesson.json"
        if sample.is_file():
            return sample
    return None


def _safe_static(rel: str) -> Path:
    root = _player_root().resolve()
    candidate = (root / rel.lstrip("/\\")).resolve()
    if root not in candidate.parents and candidate != root:
        raise HTTPException(400, "invalid path")
    if not candidate.is_file():
        raise HTTPException(404, "file not found")
    return candidate


def pack_to_nce_manifest(
    pack: dict[str, Any],
    *,
    lesson_id: str | None = None,
    title: str | None = None,
) -> dict[str, Any]:
    """Adapt reading TTS page pack → nce-player segment manifest."""
    sentences_in = pack.get("sentences") if isinstance(pack, dict) else None
    if not isinstance(sentences_in, list) or not sentences_in:
        raise HTTPException(404, "pack has no sentences")
    out_sentences: list[dict[str, Any]] = []
    for i, row in enumerate(sentences_in):
        if not isinstance(row, dict):
            continue
        text = str(row.get("text") or row.get("en") or "").strip()
        if not text:
            continue
        audio = str(row.get("audio_url") or row.get("audioUrl") or "").strip()
        out_sentences.append(
            {
                "id": str(row.get("id") if row.get("id") is not None else i),
                "en": text,
                "cn": str(row.get("cn") or row.get("translation") or ""),
                "start": float(row.get("start") or 0),
                "end": float(row.get("end") or 0),
                "audioUrl": audio,
                "ready": bool(row.get("ready", bool(audio))),
            }
        )
    if not out_sentences:
        raise HTTPException(404, "pack sentences empty after normalize")
    doc_id = str(pack.get("doc_id") or lesson_id or "lesson")
    page = pack.get("page_index")
    lid = lesson_id or (f"{doc_id}:p{page}" if page is not None else doc_id)
    return {
        "schemaVersion": 1,
        "lessonId": lid,
        "title": title or f"课文点读 · {doc_id}",
        "subtitle": f"voice={pack.get('voice') or ''} page={page}",
        "mode": "segments",
        "docId": doc_id,
        "voice": pack.get("voice"),
        "pageIndex": page,
        "sentences": out_sentences,
        "source": "reading_tts_pack",
    }


def _reading_media_exists(rel: str) -> bool:
    """True when local cache or OSS has a usable blob for reading/{rel}."""
    clean = (rel or "").replace("\\", "/").lstrip("/")
    if not clean or ".." in clean.split("/"):
        return False
    path = cm.namespace_root("reading") / clean
    try:
        if path.is_file() and path.stat().st_size > 64:
            return True
    except OSError:
        pass
    try:
        from app.services import oss_storage

        return bool(oss_storage.object_exists(f"reading/{clean}"))
    except Exception:  # noqa: BLE001
        return False


def _normalize_reading_rel(rel: str) -> str:
    clean = (rel or "").replace("\\", "/").lstrip("/")
    if clean.startswith("media/reading/"):
        clean = clean[len("media/reading/") :]
    if clean.startswith("reading/"):
        clean = clean[len("reading/") :]
    return clean


def enrich_demo_audio(data: dict[str, Any]) -> dict[str, Any]:
    """Fill empty sentence audioUrl from nce-demo/ keys or reading TTS cache.

    Sample JSON in git stays URL-free (signed OSS URLs expire). Once
    ``tools/nce_flow/generate_demo_audio.py`` has uploaded blobs, this
    resolves fresh public/signed URLs per request.

    Curriculum packs may also set top-level ``audioRel`` under
    ``reading/nce/nce-book{{N}}/audio/`` for timeline whole-lesson play.
    """
    lesson_id = str(data.get("lessonId") or "demo-nce-hello").strip() or "demo-nce-hello"
    voice = str(data.get("voice") or _DEMO_VOICE).strip() or _DEMO_VOICE
    data = dict(data)

    # Resolve whole-lesson timeline audio (authorized NCE OSS keys).
    top_audio = str(data.get("audioUrl") or data.get("audio_url") or "").strip()
    top_rel = _normalize_reading_rel(str(data.get("audioRel") or ""))
    if not top_audio and top_rel and _reading_media_exists(top_rel):
        top_audio = cm.public_url("reading", top_rel)
        data["audioRel"] = top_rel
    if top_audio:
        data["audioUrl"] = top_audio
        data["hasMedia"] = True

    sentences_in = data.get("sentences")
    if not isinstance(sentences_in, list):
        return data
    out: list[dict[str, Any]] = []
    ready = 0
    for i, row in enumerate(sentences_in):
        if not isinstance(row, dict):
            continue
        item = dict(row)
        sid = str(item.get("id") if item.get("id") is not None else i)
        en = " ".join(str(item.get("en") or item.get("text") or "").split())
        audio = str(item.get("audioUrl") or item.get("audio_url") or "").strip()
        if not audio:
            rel = _normalize_reading_rel(str(item.get("audioRel") or ""))
            if not rel:
                # Demo fallback path only — curriculum packs keep empty until OSS.
                if str(data.get("source") or "").startswith("demo") or lesson_id.startswith(
                    "demo"
                ):
                    rel = f"nce-demo/{lesson_id}/{sid}.mp3"
            if rel and _reading_media_exists(rel):
                audio = cm.public_url("reading", rel)
                item["audioRel"] = rel
            elif en and (
                str(data.get("source") or "").startswith("demo")
                or lesson_id.startswith("demo")
                or not top_rel
            ):
                hit = rsc.lookup_url(text=en, voice=voice, language="en")
                if isinstance(hit, dict) and hit.get("audio_url"):
                    audio = str(hit["audio_url"]).strip()
                    if hit.get("relative"):
                        item["audioRel"] = str(hit["relative"])
        item["en"] = en or str(item.get("en") or "")
        item["audioUrl"] = audio
        item["ready"] = bool(audio) or bool(top_audio)
        if audio or top_audio:
            ready += 1
        out.append(item)
    data["sentences"] = out
    data["voice"] = voice
    data["audioReadyCount"] = ready
    data["audioTotal"] = len(out)
    data["audioSource"] = "oss" if (ready or top_audio) else "web_speech_fallback"
    if top_audio or ready:
        data["hasMedia"] = True
    tap = str(data.get("tapRead") or "").strip()
    if not tap:
        timed = sum(
            1
            for s in out
            if float(s.get("end") or 0) > float(s.get("start") or 0)
        )
        if (top_audio or ready) and timed >= max(1, len(out) // 2):
            tap = "live"
        elif top_audio or ready:
            tap = "play_only"
        else:
            tap = "none"
        data["tapRead"] = tap
    is_demo = str(data.get("source") or "").startswith("demo") or lesson_id.startswith(
        "demo"
    )
    if is_demo:
        if ready:
            data["subtitle"] = (
                f"样例课 · {ready}/{len(out)} 句已接 OSS/API 音频（{voice}）"
            )
        else:
            data["subtitle"] = (
                "样例课（音频未上传；点读将回退 Web Speech。"
                "本机跑 tools/nce_flow/generate_demo_audio.py 上传后即生效）"
            )
    elif top_audio and tap == "play_only":
        data["subtitle"] = (
            f"新概念 · 整课音频已接 OSS（点读需句级时间轴，当前为整课播放）"
        )
    elif top_audio and tap == "live":
        data["subtitle"] = "新概念 · 整课音频 + 句级时间轴（点读可用）"
    elif not ready and not top_audio:
        data["subtitle"] = "课文文本已就绪；音频待 OSS 上传，点读可回退系统朗读"
    return data


def _inline_demo_fallback() -> dict[str, Any]:
    return {
        "schemaVersion": 1,
        "lessonId": "demo-nce-hello",
        "title": "Demo · Hello sentences",
        "mode": "segments",
        "sentences": [
            {"id": "0", "en": "Good morning.", "cn": "早上好。", "audioUrl": ""},
            {
                "id": "1",
                "en": "How are you today?",
                "cn": "你今天好吗？",
                "audioUrl": "",
            },
        ],
    }


@router.get("/demo")
async def demo_manifest() -> dict[str, Any]:
    """Built-in sample; prefers OSS/TTS demo audio, else Web Speech fallback."""
    path = _demo_sample_path()
    if path is None:
        return enrich_demo_audio(_inline_demo_fallback())
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise HTTPException(500, f"demo sample corrupt: {exc}") from exc
    if not isinstance(data, dict):
        raise HTTPException(500, "demo sample invalid")
    return enrich_demo_audio(data)


@router.get("/curriculum")
async def curriculum_manifest(
    book: int = Query(..., ge=1, le=4),
    lesson: int = Query(..., ge=1, le=200),
) -> dict[str, Any]:
    """Serve an authorized NCE curriculum lesson as an nce-player manifest.

    Audio may be empty until OSS ``media/reading/nce/`` is filled; the H5
    player falls back to Web Speech for text-only packs.
    """
    pack = nce.load_lesson_pack(book, lesson)
    if pack is None:
        raise HTTPException(404, "该课课文尚未入库")
    manifest = nce.lesson_to_player_manifest(pack)
    # Optional: resolve OSS audioRel under reading/nce/... when present.
    return enrich_demo_audio(manifest)


@router.get("/manifest")
async def lesson_manifest(
    doc_id: str = Query(..., min_length=1, max_length=220),
    voice: str = Query(""),
    page_index: int = Query(0, ge=0, le=9999),
    title: str = Query(""),
    user: User = Depends(get_current_user),
) -> dict[str, Any]:
    """Build nce-player manifest from curriculum pack or shared TTS pack."""
    del user
    parsed = nce.parse_nce_doc_id(doc_id.strip())
    if parsed is not None:
        book, lesson = parsed
        pack = nce.load_lesson_pack(book, lesson)
        if pack is None:
            raise HTTPException(404, "该课课文尚未入库")
        manifest = nce.lesson_to_player_manifest(pack)
        if (title or "").strip():
            manifest["title"] = title.strip()
        return enrich_demo_audio(manifest)

    voice_id = (voice or "").strip() or "longanfengyue"
    pack = rtq.load_shared_pack(
        doc_id=doc_id.strip(),
        voice=voice_id,
        page_index=int(page_index),
    )
    if pack is None:
        raise HTTPException(
            status_code=404,
            detail="TTS pack not ready; pregen via /api/reading/speech/pregen first",
        )
    return pack_to_nce_manifest(
        pack,
        lesson_id=f"{doc_id.strip()}:p{int(page_index)}",
        title=(title or "").strip() or None,
    )


@router.get("/static/{file_path:path}")
async def player_static(file_path: str) -> FileResponse:
    """Serve embeddable player files for browser / remote WebView smoke tests."""
    path = _safe_static(file_path)
    media = "application/octet-stream"
    lower = path.name.lower()
    if lower.endswith(".html"):
        media = "text/html; charset=utf-8"
    elif lower.endswith(".js"):
        media = "text/javascript; charset=utf-8"
    elif lower.endswith(".css"):
        media = "text/css; charset=utf-8"
    elif lower.endswith(".json"):
        media = "application/json; charset=utf-8"
    return FileResponse(path, media_type=media)
