"""Curated drama highlight clips (short OSS-hosted segments + subtitles)."""

from __future__ import annotations

import json
import logging
from pathlib import Path
from typing import Any
from urllib.parse import quote

logger = logging.getLogger(__name__)

_CATALOG_CACHE: dict[str, Any] | None = None


def catalog_path() -> Path:
    return Path(__file__).resolve().parents[2] / "data" / "drama_highlights.json"


def _load_catalog() -> dict[str, Any]:
    global _CATALOG_CACHE
    if _CATALOG_CACHE is not None:
        return _CATALOG_CACHE
    path = catalog_path()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        _CATALOG_CACHE = raw if isinstance(raw, dict) else {}
    except Exception:
        logger.exception("drama highlights catalog read failed %s", path)
        _CATALOG_CACHE = {}
    return _CATALOG_CACHE


def oss_redirect_path(relative: str) -> str:
    rel = (relative or "").strip().lstrip("/")
    return f"/api/content/media/oss-redirect?rel={quote(rel, safe='')}"


def list_clips(*, series_slug: str | None = None) -> list[dict[str, Any]]:
    catalog = _load_catalog()
    rows = catalog.get("clips") if isinstance(catalog.get("clips"), list) else []
    want = (series_slug or "").strip().lower()
    out: list[dict[str, Any]] = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        slug = str(row.get("series_slug") or catalog.get("series_slug") or "").strip().lower()
        if want and slug != want:
            continue
        clip_id = str(row.get("clip_id") or "").strip()
        video_rel = str(row.get("video_rel") or "").strip()
        if not clip_id or not video_rel:
            continue
        en_rel = str(row.get("subtitle_en_rel") or "").strip()
        zh_rel = str(row.get("subtitle_zh_rel") or "").strip()
        payload = dict(row)
        payload["series_slug"] = slug
        payload["watch_url"] = oss_redirect_path(video_rel)
        if en_rel:
            payload["subtitle_en_url"] = oss_redirect_path(en_rel)
        if zh_rel:
            payload["subtitle_zh_url"] = oss_redirect_path(zh_rel)
        out.append(payload)
    return out


def catalog_meta() -> dict[str, Any]:
    catalog = _load_catalog()
    return {
        "version": catalog.get("version"),
        "series_slug": catalog.get("series_slug"),
        "clip_count": len(list_clips()),
    }