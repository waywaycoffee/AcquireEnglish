"""Lazy-loaded local Qwen3-TTS synthesis (CustomVoice 0.6B)."""
from __future__ import annotations

import os
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

try:
    from .config import map_reading_voice, resolve_model_path
except ImportError:
    from config import map_reading_voice, resolve_model_path

_MODEL: Any = None

# Batched generate_custom_voice is ~3–6× faster than one sentence at a time
# (measured on 5060 Ti: batch8 ≈ 5.8× vs sequential).
# batch=12 can OOM on long HP pages (~16GB); 8 is the stable default.
DEFAULT_BATCH = max(1, int(os.environ.get("QWEN3_TTS_BATCH", "8")))


def _pick_attn() -> str:
    if os.environ.get("QWEN3_TTS_ATTN", "").strip():
        return os.environ["QWEN3_TTS_ATTN"].strip()
    return "sdpa"


def release_model() -> None:
    """Drop the loaded weights so the process can return VRAM to the OS."""
    global _MODEL
    model = _MODEL
    _MODEL = None
    del model
    import gc

    gc.collect()
    try:
        import torch

        if torch.cuda.is_available():
            torch.cuda.empty_cache()
    except Exception:
        pass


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


def _normalize_lang(language: str | None, mapped: dict[str, str]) -> str:
    lang = language or mapped.get("language") or "Auto"
    if lang.lower() in ("en", "english"):
        return "English"
    if lang.lower() in ("zh", "cn", "chinese"):
        return "Chinese"
    return lang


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
    lang = _normalize_lang(language, mapped)
    model = get_model()
    # 0.6B CustomVoice ignores instruct inside qwen_tts; pass None explicitly.
    wavs, sr = model.generate_custom_voice(
        text=text,
        language=lang,
        speaker=mapped["speaker"],
        instruct=None,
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


def synthesize_batch_wavs(
    texts: list[str],
    *,
    voice: str = "longanfengyue",
    language: str | None = None,
) -> tuple[list[Any], int]:
    """Generate wav arrays for many sentences in one GPU forward (batched)."""
    cleaned: list[str] = []
    for raw in texts:
        text = " ".join((raw or "").split())
        if not text:
            raise ValueError("empty text in batch")
        cleaned.append(text)
    if not cleaned:
        return [], 24000
    mapped = map_reading_voice(voice)
    lang = _normalize_lang(language, mapped)
    speaker = mapped["speaker"]
    n = len(cleaned)
    model = get_model()
    wavs, sr = model.generate_custom_voice(
        text=cleaned,
        language=[lang] * n,
        speaker=[speaker] * n,
        instruct=None,
    )
    return list(wavs), int(sr)


def synthesize_batch_to_mp3s(
    texts: list[str],
    out_dir: Path,
    *,
    voice: str = "longanfengyue",
    language: str = "en",
) -> list[Path]:
    """Batch-GPU synthesize then parallel ffmpeg encode to mp3 files."""
    import soundfile as sf

    out_dir.mkdir(parents=True, exist_ok=True)
    wavs, sr = synthesize_batch_wavs(texts, voice=voice, language=language)
    wav_paths: list[Path] = []
    mp3_paths: list[Path] = []
    for i, wav in enumerate(wavs):
        wav_path = out_dir / f"{i}.wav"
        mp3_path = out_dir / f"{i}.mp3"
        sf.write(str(wav_path), wav, sr)
        wav_paths.append(wav_path)
        mp3_paths.append(mp3_path)

    def _enc(pair: tuple[Path, Path]) -> bool:
        return wav_to_mp3(pair[0], pair[1])

    with ThreadPoolExecutor(max_workers=min(8, max(1, len(wav_paths)))) as pool:
        oks = list(pool.map(_enc, zip(wav_paths, mp3_paths)))
    if not all(oks):
        bad = [i for i, ok in enumerate(oks) if not ok]
        raise RuntimeError(f"ffmpeg mp3 encode failed for indices {bad}")
    return mp3_paths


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
