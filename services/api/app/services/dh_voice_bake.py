"""Bake digital-human lesson lines into one persona voice (OSS content-address).

Guided lessons speak sentence by sentence. Product policy bans ECS CosyVoice
and the 5060 Ti Qwen3 queue is batch-only, so an unbaked line fell back to the
phone's system TTS — that is the "讲课音色不一致/难听" complaint. Bake each
segment line once through the oral-coach pipeline (same persona voice used by
reading and the speaking coach) and store it in OSS.

Storage: `dh_scripts_tts/<script>/<node>-{narr,demo}.mp3` (media-relative key);
`digital_human_scripts.media_ready_script` signs it per request, so no URL in
the script json ever expires.
"""
from __future__ import annotations

import json
import logging
import os
import threading
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

logger = logging.getLogger(__name__)

DEFAULT_BASE = "https://acquireenglish.curlhairai.com/coach"
DEFAULT_VOICE = "longanfengyue_v3.1"
DEFAULT_PERSONA = "mia"
MIN_LINE = 4
_REL_ROOT = "dh_scripts_tts"


def coach_base() -> str:
    return (os.environ.get("DH_VOICE_BAKE_BASE") or DEFAULT_BASE).strip()


def _has_chinese(text: str) -> bool:
    return any("\u4e00" <= ch <= "\u9fff" for ch in text)


def _skip_demo(seg: dict[str, Any]) -> bool:
    """Mirror the client: choice/translate/express turns never voice the demo."""
    q = seg.get("question") or {}
    if not isinstance(q, dict):
        return False
    if q.get("is_choice") or q.get("is_translate") or q.get("is_express"):
        return True
    kind = str(q.get("kind") or q.get("type") or "").lower()
    return kind in {"choice", "translate", "express"}


def synth_and_upload(text: str, *, rel: str, voice: str, persona: str, language: str) -> bool:
    """One line → pipeline → OSS. Returns True when the key now exists."""
    body = {
        "text": text,
        "digital_human_id": persona,
        "tts_voice": voice,
        "language": language,
    }
    req = urllib.request.Request(
        f"{coach_base().rstrip('/')}/api/tts/speak",
        data=json.dumps(body, ensure_ascii=False).encode(),
        headers={"content-type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=90) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    src = str(payload.get("tts_url") or "").strip()
    if not src:
        raise RuntimeError(f"empty tts_url: {payload}")
    if not src.startswith("http"):
        src = f"{coach_base().rstrip('/')}{src}"
    with urllib.request.urlopen(src, timeout=60) as resp:
        audio = resp.read()
    if len(audio) < 512:
        raise RuntimeError(f"audio too small: {len(audio)}B")
    from app.services.oss_storage import put_bytes

    put_bytes(rel, audio, content_type="audio/mpeg")
    return True


def bake_script_payload(
    payload: dict[str, Any],
    *,
    voice: str = DEFAULT_VOICE,
    persona: str = DEFAULT_PERSONA,
    force: bool = False,
) -> tuple[int, int]:
    """Fill narration_audio_url / demo_audio_url in place. (made, skipped)."""
    script_id = str(payload.get("script_id") or payload.get("lesson_id") or "script").strip()
    made = skipped = 0
    for seg in payload.get("segments") or []:
        if not isinstance(seg, dict):
            continue
        node = str(seg.get("node_id") or "").strip() or "seg"
        narration = str(seg.get("narration") or "").strip()
        demo = str(seg.get("demo_text") or "").strip()
        jobs: list[tuple[str, str, str, str]] = []
        if len(narration) >= MIN_LINE:
            jobs.append(
                (
                    "narration_audio_url",
                    narration,
                    "zh" if _has_chinese(narration) else "en",
                    "narr",
                )
            )
        if len(demo) >= MIN_LINE and demo != narration and not _skip_demo(seg):
            jobs.append(
                ("demo_audio_url", demo, "zh" if _has_chinese(demo) else "en", "demo")
            )
        has_baked = any(str(seg.get(f) or "").strip() for f, _t, _l, _g in jobs)
        for field, text, lang, tag in jobs:
            if not force and str(seg.get(field) or "").strip():
                skipped += 1
                continue
            rel = f"{_REL_ROOT}/{script_id}/{node}-{tag}.mp3"
            try:
                synth_and_upload(
                    text, rel=rel, voice=voice, persona=persona, language=lang
                )
            except (urllib.error.URLError, RuntimeError, TimeoutError) as exc:
                logger.warning("dh bake %s/%s %s failed: %s", script_id, node, field, exc)
                continue
            seg[field] = rel
            made += 1
        if has_baked or made:
            # Client only plays baked clips recorded for the selected persona.
            seg["audio_persona"] = persona
    return made, skipped


def bake_script_file(path: Path, *, force: bool = False, backup: bool = True) -> int:
    payload = json.loads(path.read_text(encoding="utf-8"))
    made, _ = bake_script_payload(payload, force=force)
    if not made:
        return 0
    if backup:
        bak = path.with_suffix(path.suffix + ".bak-bake")
        if not bak.exists():
            bak.write_text(
                json.dumps(
                    json.loads(path.read_text(encoding="utf-8")),
                    ensure_ascii=False,
                    indent=2,
                ),
                encoding="utf-8",
            )
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    _sync_basic_row(path, payload)
    return made


def _sync_basic_row(path: Path, payload: dict[str, Any]) -> None:
    """Basic lessons are served from the DB row, not the file — keep them equal."""
    stem = Path(path).stem
    if not stem.startswith("basic_"):
        return
    try:
        from app.services.basic_lesson_store import update_script_json

        update_script_json(stem, payload)
    except Exception as exc:  # noqa: BLE001 — file stays authoritative for retries
        logger.warning("dh bake db sync %s failed: %s", stem, exc)


def schedule(path: Path) -> None:
    """Bake a freshly saved lesson in a daemon thread (never blocks the API)."""
    if (os.environ.get("DH_VOICE_BAKE") or "1").strip() in {"0", "false", "off"}:
        return

    def _run() -> None:
        try:
            made = bake_script_file(Path(path))
            logger.info("dh bake %s: %s lines", Path(path).name, made)
        except Exception as exc:  # noqa: BLE001 — baking is best effort
            logger.warning("dh bake %s failed: %s", path, exc)

    threading.Thread(target=_run, name="dh-voice-bake", daemon=True).start()
