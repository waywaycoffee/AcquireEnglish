"""Lazy-loaded local Qwen3-TTS synthesis (CustomVoice 0.6B)."""
from __future__ import annotations

import os
import subprocess
import tempfile
from pathlib import Path
from typing import Any

try:
    from .config import map_reading_voice, resolve_model_path
except ImportError:
    from config import map_reading_voice, resolve_model_path

_MODEL: Any = None


def _pick_attn() -> str:
    if os.environ.get("QWEN3_TTS_ATTN", "").strip():
        return os.environ["QWEN3_TTS_ATTN"].strip()
    return "sdpa"


def get_model():
    global _MODEL
    if _MODEL is not None:
        return _MODEL
    import torch
    from qwen_tts import Qwen3TTSModel

    path = resolve_model_path()
    path_arg = str(path) if path.exists() else str(path)
    kwargs: dict[str, Any] = {
        "device_map": os.environ.get("QWEN3_TTS_DEVICE", "cuda:0"),
        "dtype": torch.bfloat16,
    }
    attn = _pick_attn()
    try:
        kwargs["attn_implementation"] = attn
        _MODEL = Qwen3TTSModel.from_pretrained(path_arg, **kwargs)
    except Exception:
        kwargs.pop("attn_implementation", None)
        _MODEL = Qwen3TTSModel.from_pretrained(path_arg, **kwargs)
    return _MODEL


def synthesize_wav(
    text: str,
    out_wav: Path,
    *,
    voice: str = "longanfengyue",
    language: str | None = None,
) -> Path:
    import soundfile as sf

    text = " ".join((text or "").split())
    if not text:
        raise ValueError("empty text")
    mapped = map_reading_voice(voice)
    lang = language or mapped.get("language") or "Auto"
    if lang.lower() in ("en", "english"):
        lang = "English"
    elif lang.lower() in ("zh", "cn", "chinese"):
        lang = "Chinese"

    model = get_model()
    instruct = mapped.get("instruct") or ""
    wavs, sr = model.generate_custom_voice(
        text=text,
        language=lang,
        speaker=mapped["speaker"],
        instruct=instruct,
    )
    out_wav.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(out_wav), wavs[0], sr)
    return out_wav


def wav_to_mp3(wav_path: Path, mp3_path: Path) -> bool:
    ffmpeg = os.environ.get("FFMPEG", "ffmpeg")
    result = subprocess.run(
        [
            ffmpeg,
            "-y",
            "-i",
            str(wav_path),
            "-codec:a",
            "libmp3lame",
            "-q:a",
            "4",
            str(mp3_path),
        ],
        capture_output=True,
        check=False,
    )
    return result.returncode == 0 and mp3_path.is_file() and mp3_path.stat().st_size > 64


def synthesize_to_mp3(
    text: str,
    mp3_path: Path,
    *,
    voice: str = "longanfengyue",
    language: str = "en",
) -> bool:
    with tempfile.TemporaryDirectory(prefix="qwen3-tts-") as folder:
        wav = Path(folder) / "out.wav"
        synthesize_wav(text, wav, voice=voice, language=language)
        return wav_to_mp3(wav, mp3_path)


def synthesize_to_file(
    text: str,
    out_path: Path,
    *,
    voice: str = "longanfengyue",
    language: str = "en",
) -> bool:
    if out_path.suffix.lower() == ".mp3":
        return synthesize_to_mp3(text, out_path, voice=voice, language=language)
    synthesize_wav(text, out_path, voice=voice, language=language)
    return out_path.is_file() and out_path.stat().st_size > 64