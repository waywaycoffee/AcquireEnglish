"""Sentence-level tap-to-read manifests (EchoFlow / nce-flow style).

Boundary vs tapbooks:
- nce-player = sentence text + timeline / per-sentence OSS audio
- tapbooks   = PDF canvas word hotspots
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse

from app.deps import get_current_user
from app.models import User
from app.services import reading_tts_queue as rtq

router = APIRouter(prefix="/reading/nce-player", tags=["reading-nce-player"])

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


@router.get("/demo")
async def demo_manifest() -> dict[str, Any]:
    """Built-in sample (no vendor keys; audio may use Web Speech fallback)."""
    path = _demo_sample_path()
    if path is None:
        # Minimal inline fallback if sample file absent on ECS.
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
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise HTTPException(500, f"demo sample corrupt: {exc}") from exc
    if not isinstance(data, dict):
        raise HTTPException(500, "demo sample invalid")
    return data


@router.get("/manifest")
async def lesson_manifest(
    doc_id: str = Query(..., min_length=1, max_length=220),
    voice: str = Query(""),
    page_index: int = Query(0, ge=0, le=9999),
    title: str = Query(""),
    user: User = Depends(get_current_user),
) -> dict[str, Any]:
    """Build nce-player manifest from a shared TTS pack on ECS."""
    del user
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
