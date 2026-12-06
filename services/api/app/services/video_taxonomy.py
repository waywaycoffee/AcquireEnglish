"""Load canonical video_taxonomy.json for App / ops."""

from __future__ import annotations

import json
import logging
from pathlib import Path
from typing import Any

logger = logging.getLogger(__name__)

_CACHE: dict[str, Any] | None = None


def taxonomy_path() -> Path:
    return Path(__file__).resolve().parents[2] / "data" / "video_taxonomy.json"


def load_video_taxonomy(*, force_reload: bool = False) -> dict[str, Any]:
    global _CACHE
    if _CACHE is not None and not force_reload:
        return _CACHE
    path = taxonomy_path()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        _CACHE = raw if isinstance(raw, dict) else {}
    except Exception:
        logger.exception("video_taxonomy read failed %s", path)
        _CACHE = {}
    return _CACHE
