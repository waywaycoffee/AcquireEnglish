"""Persisted reading TTS voice catalog selection for all users.

Admin console chooses which CosyVoice / Qwen voices are enabled for reading
pregen and App pickers. Defaults match the historical emotional female+male pair.
"""

from __future__ import annotations

import json
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from app.config import settings

_LOCK = threading.Lock()

# Keep in sync with reading_speech.VOICE_LABELS / BOOK_* defaults.
DEFAULT_FEMALE = "longanfengyue_v3.1"
DEFAULT_MALE = "xunanchuan_v3.1"
DEFAULT_SELECTED = [DEFAULT_FEMALE, DEFAULT_MALE]

KNOWN_GENDER: dict[str, str] = {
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


def _path() -> Path:
    return Path(settings.media_cache_dir) / "reading" / "voice_settings.json"


def _default_payload() -> dict[str, Any]:
    return {
        "selected": list(DEFAULT_SELECTED),
        "default_female": DEFAULT_FEMALE,
        "default_male": DEFAULT_MALE,
        "updated_at": None,
        "note": "Admin-selected reading voices for all users",
    }


def load() -> dict[str, Any]:
    path = _path()
    if not path.is_file():
        return _default_payload()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return _default_payload()
    if not isinstance(raw, dict):
        return _default_payload()
    selected = [
        str(v).strip()
        for v in (raw.get("selected") or [])
        if str(v).strip()
    ]
    if not selected:
        selected = list(DEFAULT_SELECTED)
    female = str(raw.get("default_female") or "").strip() or DEFAULT_FEMALE
    male = str(raw.get("default_male") or "").strip() or DEFAULT_MALE
    if female not in selected:
        female = next(
            (v for v in selected if KNOWN_GENDER.get(v) == "female"),
            selected[0],
        )
    if male not in selected:
        male = next(
            (v for v in selected if KNOWN_GENDER.get(v) == "male"),
            selected[-1],
        )
    return {
        "selected": selected,
        "default_female": female,
        "default_male": male,
        "updated_at": raw.get("updated_at"),
        "note": raw.get("note") or "Admin-selected reading voices for all users",
    }


def save(
    *,
    selected: list[str],
    default_female: str | None = None,
    default_male: str | None = None,
    allowed: set[str] | None = None,
) -> dict[str, Any]:
    cleaned: list[str] = []
    seen: set[str] = set()
    for item in selected:
        voice = str(item or "").strip()
        if not voice or voice in seen:
            continue
        if allowed is not None and voice not in allowed:
            continue
        seen.add(voice)
        cleaned.append(voice)
    if not cleaned:
        raise ValueError("至少选择一种音色")
    female = (default_female or "").strip()
    male = (default_male or "").strip()
    if female not in cleaned:
        female = next(
            (v for v in cleaned if KNOWN_GENDER.get(v) == "female"),
            cleaned[0],
        )
    if male not in cleaned:
        male = next(
            (v for v in cleaned if KNOWN_GENDER.get(v) == "male"),
            cleaned[-1],
        )
    payload = {
        "selected": cleaned,
        "default_female": female,
        "default_male": male,
        "updated_at": datetime.now(timezone.utc).isoformat(),
        "note": "Admin-selected reading voices for all users",
    }
    path = _path()
    with _LOCK:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".json.tmp")
        tmp.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        tmp.replace(path)
    return payload


def active_voices() -> list[str]:
    return list(load()["selected"])


def book_defaults() -> tuple[str, str]:
    data = load()
    return str(data["default_female"]), str(data["default_male"])
