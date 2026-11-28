"""Local Qwen3-TTS paths and voice mapping for reading worker."""
from __future__ import annotations

import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DEFAULT_MODEL_ID = "Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice"
DEFAULT_MODEL_DIR = ROOT / "models" / "Qwen3-TTS-12Hz-0.6B-CustomVoice"

# CosyVoice / DashScope ids → Qwen3 CustomVoice speaker + optional style instruct.
READING_VOICE_MAP: dict[str, dict[str, str]] = {
    "longanfengyue": {
        "speaker": "Serena",
        "language": "English",
        "instruct": "Warm, expressive narration for audiobook reading.",
    },
    "longze_v3.1": {
        "speaker": "Ryan",
        "language": "English",
        "instruct": "Magnetic, emotionally engaged male narration.",
    },
    "longanlufeng": {
        "speaker": "Ryan",
        "language": "English",
        "instruct": "",
    },
}


def resolve_model_path() -> Path:
    explicit = (os.environ.get("QWEN3_TTS_MODEL_DIR") or "").strip()
    if explicit:
        return Path(explicit)
    if DEFAULT_MODEL_DIR.is_dir() and any(DEFAULT_MODEL_DIR.iterdir()):
        return DEFAULT_MODEL_DIR
    return Path(DEFAULT_MODEL_ID)


def map_reading_voice(voice: str) -> dict[str, str]:
    key = (voice or "").strip()
    if key in READING_VOICE_MAP:
        return dict(READING_VOICE_MAP[key])
    return dict(READING_VOICE_MAP["longanfengyue"])