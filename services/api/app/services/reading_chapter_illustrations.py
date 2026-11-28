"""Chapter illustration manifests for long-form reading (ECS / OSS only).

Files live under ``{media_cache_dir}/reading/illustrations/{slug}/`` with
``manifest.json`` per book and optional ``index.json`` for doc_id lookup.
"""
from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any

from app.services import content_media as cm


def doc_slug(doc_id: str) -> str:
    raw = (doc_id or "").strip().lower()
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]
    safe = re.sub(r"[^a-z0-9]+", "-", raw.replace(":", "_")).strip("-")[:48]
    return f"{safe}-{digest}" if safe else digest


def _ill_root() -> Path:
    root = cm.namespace_root("reading") / "illustrations"
    root.mkdir(parents=True, exist_ok=True)
    return root


def _index_path() -> Path:
    return _ill_root() / "index.json"


def _load_index() -> dict[str, Any]:
    path = _index_path()
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def _manifest_path_for_doc(doc_id: str) -> Path | None:
    doc_id = (doc_id or "").strip()
    if not doc_id:
        return None
    index = _load_index()
    hit = index.get(doc_id)
    if isinstance(hit, dict):
        slug = str(hit.get("slug") or "").strip()
        if slug:
            path = _ill_root() / slug / "manifest.json"
            if path.is_file():
                return path
    slug = doc_slug(doc_id)
    path = _ill_root() / slug / "manifest.json"
    if path.is_file():
        return path
    # Fallback: scan index values for matching doc_id inside manifest files
    root = _ill_root()
    if not root.is_dir():
        return None
    for child in root.iterdir():
        if not child.is_dir():
            continue
        mf = child / "manifest.json"
        if not mf.is_file():
            continue
        try:
            data = json.loads(mf.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if isinstance(data, dict) and str(data.get("doc_id") or "") == doc_id:
            return mf
    return None


def _with_urls(manifest: dict[str, Any]) -> dict[str, Any]:
    chapters = []
    for ch in manifest.get("chapters") or []:
        if not isinstance(ch, dict):
            continue
        rel = str(ch.get("relative") or "").strip()
        image_url = cm.public_url("reading", rel) if rel else None
        chapters.append({**ch, "image_url": image_url})
    out = {**manifest, "chapters": chapters}
    slug = str(manifest.get("slug") or "")
    if slug:
        out["manifest_path"] = f"illustrations/{slug}/manifest.json"
    return out


def load_manifest(doc_id: str) -> dict[str, Any] | None:
    path = _manifest_path_for_doc(doc_id)
    if path is None:
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    if not isinstance(data, dict):
        return None
    return _with_urls(data)


def list_manifests() -> list[dict[str, Any]]:
    root = _ill_root()
    if not root.is_dir():
        return []
    out: list[dict[str, Any]] = []
    for child in sorted(root.iterdir()):
        mf = child / "manifest.json"
        if not mf.is_file():
            continue
        try:
            data = json.loads(mf.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if isinstance(data, dict):
            out.append(
                {
                    "doc_id": data.get("doc_id"),
                    "slug": data.get("slug") or child.name,
                    "title": data.get("title") or "",
                    "chapter_count": len(data.get("chapters") or []),
                }
            )
    return out