"""Admin-controlled compute routing: local GPU vs Alibaba Bailian / Ark.

Persisted under ``media_cache_dir/misc/compute_routing.json``.

Hard product rule (2026-12-12): **no CosyVoice / Bailian TTS**. Batch + online
dubbing stays on RTX 5060 Ti (Qwen3-TTS); LLM inference on RX 7900 XTX.
``tts_batch=dashscope`` is rejected and drain/RPC CosyVoice gates stay closed.
"""

from __future__ import annotations

import json
import logging
import os
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Literal

from app.config import settings
from app.services.content_media import media_cache_root

logger = logging.getLogger("compute_routing")

_LOCK = threading.Lock()

Preset = Literal["local_gpu_first", "cloud_bailian", "custom"]
TtsBatch = Literal["local_gpu", "dashscope"]
TtsOnline = Literal["dashscope", "local_gpu", "off"]
ImageBatch = Literal["local_gpu", "ark", "wanx", "off"]
AsrBatch = Literal["local_gpu", "dashscope"]
AsrOnline = Literal["dashscope", "local_gpu", "off"]

PRESETS: dict[str, dict[str, str]] = {
    "local_gpu_first": {
        "tts_batch": "local_gpu",
        "tts_online": "local_gpu",
        "image_batch": "local_gpu",
        "asr_batch": "local_gpu",
        "asr_online": "local_gpu",
    },
    # Kept for admin UI compatibility — TTS is still forced off CosyVoice.
    "cloud_bailian": {
        "tts_batch": "local_gpu",
        "tts_online": "local_gpu",
        "image_batch": "ark",
        "asr_batch": "dashscope",
        "asr_online": "dashscope",
    },
}

_CHOICES = {
    # dashscope retained only so old JSON loads; _normalize remaps to local_gpu.
    "tts_batch": {"local_gpu", "dashscope"},
    "tts_online": {"dashscope", "local_gpu", "off"},
    "image_batch": {"local_gpu", "ark", "wanx", "off"},
    "asr_batch": {"local_gpu", "dashscope"},
    "asr_online": {"dashscope", "local_gpu", "off"},
}

_LABELS = {
    "tts_batch": {
        "local_gpu": "本机 GPU（5060 Ti Qwen3-TTS；禁止 CosyVoice）",
        "dashscope": "已禁用（禁止百炼 CosyVoice）",
    },
    "tts_online": {
        "dashscope": "已禁用（禁止百炼 CosyVoice；请用 5060）",
        "local_gpu": "本机 5060 Ti Qwen3-TTS（需 Tailscale）",
        "off": "关闭在线 TTS",
    },
    "image_batch": {
        "local_gpu": "本机 GPU（7900 XTX 批跑，云端不出图）",
        "ark": "火山方舟 Seedream（闪卡现路径）",
        "wanx": "百炼万相 wanx（按张计费）",
        "off": "关闭云端出图",
    },
    "asr_batch": {
        "local_gpu": "本机 GPU Whisper 批处理",
        "dashscope": "百炼文件转写",
    },
    "asr_online": {
        "dashscope": "百炼在线 ASR",
        "local_gpu": "本机 Whisper（需 worker）",
        "off": "关闭在线 ASR",
    },
}


def _path() -> Path:
    root = media_cache_root() / "misc"
    root.mkdir(parents=True, exist_ok=True)
    return root / "compute_routing.json"


def _default_payload() -> dict[str, Any]:
    return {
        "preset": "local_gpu_first",
        "tts_batch": "local_gpu",
        "tts_online": "local_gpu",
        "image_batch": "local_gpu",
        "asr_batch": "local_gpu",
        "asr_online": "local_gpu",
        "updated_at": None,
        "updated_by": None,
        "note": "写死：配音仅 5060 Qwen3-TTS；推理仅 7900；禁止 CosyVoice。",
    }


def _coerce(key: str, value: Any, fallback: str) -> str:
    raw = str(value or "").strip()
    if raw in _CHOICES[key]:
        return raw
    return fallback


def _normalize(raw: dict[str, Any] | None) -> dict[str, Any]:
    base = _default_payload()
    if not isinstance(raw, dict):
        return base
    preset = str(raw.get("preset") or "").strip()
    if preset not in {"local_gpu_first", "cloud_bailian", "custom"}:
        preset = "custom"
    tts_batch = _coerce("tts_batch", raw.get("tts_batch"), base["tts_batch"])
    tts_online = _coerce("tts_online", raw.get("tts_online"), base["tts_online"])
    # Hard ban: never keep CosyVoice / Bailian TTS routes active.
    if tts_batch == "dashscope":
        tts_batch = "local_gpu"
    if tts_online == "dashscope":
        tts_online = "local_gpu"
    out = {
        "preset": preset,
        "tts_batch": tts_batch,
        "tts_online": tts_online,
        "image_batch": _coerce(
            "image_batch", raw.get("image_batch"), base["image_batch"]
        ),
        "asr_batch": _coerce("asr_batch", raw.get("asr_batch"), base["asr_batch"]),
        "asr_online": _coerce("asr_online", raw.get("asr_online"), base["asr_online"]),
        "updated_at": raw.get("updated_at"),
        "updated_by": raw.get("updated_by"),
        "note": str(raw.get("note") or base["note"]),
    }
    return out


def load() -> dict[str, Any]:
    path = _path()
    if not path.is_file():
        return _default_payload()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        logger.warning("compute_routing load failed: %s", exc)
        return _default_payload()
    return _normalize(raw)


def snapshot() -> dict[str, Any]:
    cfg = load()
    return {
        **cfg,
        "persist_path": str(_path()),
        "presets": {
            key: {
                "id": key,
                "label": (
                    "本机 GPU 优先（省百炼批处理费）"
                    if key == "local_gpu_first"
                    else "全走云端（百炼 / 方舟）"
                ),
                "routes": value,
            }
            for key, value in PRESETS.items()
        },
        "labels": _LABELS,
        "effective": {
            "ecs_tts_drain_allowed": ecs_tts_drain_allowed(),
            "cloud_tts_rpc_allowed": cloud_tts_rpc_allowed(),
            "online_tts_provider": online_tts_provider(),
            "image_provider": image_provider(),
            "cloud_image_allowed": cloud_image_allowed(),
            "online_asr_provider": online_asr_provider(),
            "batch_asr_provider": batch_asr_provider(),
            "cloud_asr_online_allowed": cloud_asr_online_allowed(),
        },
        "env_hints": {
            "READING_ALLOW_ECS_TTS_DRAIN": (
                os.environ.get("READING_ALLOW_ECS_TTS_DRAIN") or ""
            ).strip(),
            "READING_ALLOW_CLOUD_TTS": (
                os.environ.get("READING_ALLOW_CLOUD_TTS") or ""
            ).strip(),
            "dashscope_configured": bool((settings.dashscope_api_key or "").strip()),
            "ark_configured": bool((settings.ark_api_key or "").strip()),
        },
    }


def save(
    *,
    preset: str | None = None,
    tts_batch: str | None = None,
    tts_online: str | None = None,
    image_batch: str | None = None,
    asr_batch: str | None = None,
    asr_online: str | None = None,
    note: str | None = None,
    updated_by: str | None = None,
) -> dict[str, Any]:
    with _LOCK:
        current = load()
        preset_id = str(preset or "").strip()
        if preset_id in PRESETS:
            current.update(PRESETS[preset_id])
            current["preset"] = preset_id
            current["note"] = (
                "一键：5060 配音 + 7900 推理；禁止 CosyVoice。"
                if preset_id == "local_gpu_first"
                else "云端仅允许非 TTS（如 ASR/出图）；TTS 仍强制本机 5060。"
            )
        else:
            current["preset"] = "custom"
            if tts_batch is not None:
                current["tts_batch"] = _coerce(
                    "tts_batch", tts_batch, current["tts_batch"]
                )
            if tts_online is not None:
                current["tts_online"] = _coerce(
                    "tts_online", tts_online, current["tts_online"]
                )
            if image_batch is not None:
                current["image_batch"] = _coerce(
                    "image_batch", image_batch, current["image_batch"]
                )
            if asr_batch is not None:
                current["asr_batch"] = _coerce(
                    "asr_batch", asr_batch, current["asr_batch"]
                )
            if asr_online is not None:
                current["asr_online"] = _coerce(
                    "asr_online", asr_online, current["asr_online"]
                )
            if note is not None:
                current["note"] = str(note).strip() or current["note"]

        # If individual fields match a preset, snap the label.
        for pid, routes in PRESETS.items():
            if all(current[k] == v for k, v in routes.items()):
                current["preset"] = pid
                break
        else:
            current["preset"] = "custom"

        # Final clamp — CosyVoice batch/online can never be persisted.
        if current.get("tts_batch") == "dashscope":
            current["tts_batch"] = "local_gpu"
        if current.get("tts_online") == "dashscope":
            current["tts_online"] = "local_gpu"

        current["updated_at"] = datetime.now(timezone.utc).isoformat()
        current["updated_by"] = (updated_by or "admin").strip() or "admin"
        path = _path()
        path.write_text(
            json.dumps(current, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        logger.info(
            "compute_routing saved preset=%s tts_batch=%s image=%s asr_batch=%s",
            current["preset"],
            current["tts_batch"],
            current["image_batch"],
            current["asr_batch"],
        )
        return snapshot()


def _env_truthy(name: str) -> bool:
    return (os.environ.get(name) or "").strip().lower() in {
        "1",
        "true",
        "yes",
        "on",
    }


def ecs_tts_drain_allowed() -> bool:
    """ECS CosyVoice drain is permanently disabled (no Bailian TTS)."""
    return False


def cloud_tts_rpc_allowed() -> bool:
    """On-demand ECS CosyVoice synthesize is permanently disabled."""
    return False


def cosyvoice_forbidden() -> bool:
    """Product hard-ban: DashScope CosyVoice must not run anywhere."""
    return True


def online_tts_provider() -> str:
    return load()["tts_online"]


def online_tts_allowed() -> bool:
    return online_tts_provider() != "off"


def image_provider() -> str:
    return load()["image_batch"]


def cloud_image_allowed() -> bool:
    return image_provider() in {"ark", "wanx"}


def batch_asr_provider() -> str:
    return load()["asr_batch"]


def online_asr_provider() -> str:
    return load()["asr_online"]


def cloud_asr_online_allowed() -> bool:
    return online_asr_provider() == "dashscope"


def cloud_asr_batch_allowed() -> bool:
    return batch_asr_provider() == "dashscope"
