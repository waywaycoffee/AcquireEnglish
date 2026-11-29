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


def catalog_stable_doc_id(source_id: str) -> str:
    """Shelf id for a catalog entry: ``catalog_`` + sha1(source id)[:16].

    Matches ``ReadingCatalogEntry.stableDocId`` in the Flutter app. Featured
    Standard Ebooks use source id ``se:author/slug`` (new-release rows use
    ``se-new:author/slug``).
    """
    raw = source_id or ""
    digest = hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]
    return f"catalog_{digest}"


# Chinese / short titles are not stored on already-seeded manifests.
_EXTRA_TITLES: dict[str, tuple[str, ...]] = {
    "se:l-frank-baum/the-wonderful-wizard-of-oz": (
        "the wonderful wizard of oz",
        "wonderful wizard of oz",
        "wizard of oz",
        "绿野仙踪",
    ),
    "se:lewis-carroll/alices-adventures-in-wonderland": (
        "alice's adventures in wonderland",
        "alices adventures in wonderland",
        "alice in wonderland",
        "爱丽丝漫游奇境",
        "爱丽丝梦游仙境",
    ),
}

_TAIL_RE = re.compile(r"\s*[（(]([^）)]{1,80})[）)]\s*$")


def _norm_piece(text: str) -> str:
    text = (text or "").strip().lower()
    text = text.replace("’", "'").replace("‘", "'").replace("`", "'")
    text = re.sub(r"\s+", " ", text)
    return text


def title_keys(*parts: str) -> set[str]:
    """Normalized title keys, including a trailing Chinese parenthetical."""
    keys: set[str] = set()
    for part in parts:
        raw = _norm_piece(part)
        if len(raw) < 2:
            continue
        keys.add(raw)
        match = _TAIL_RE.search(raw)
        base = raw
        if match:
            inner = _norm_piece(match.group(1))
            base = _norm_piece(_TAIL_RE.sub("", raw))
            if len(inner) >= 2:
                keys.add(inner)
            if len(base) >= 2:
                keys.add(base)
        folded = base.replace("'", "")
        folded = re.sub(r"[^a-z0-9\u4e00-\u9fff]+", " ", folded)
        folded = re.sub(r"\s+", " ", folded).strip()
        if len(folded) >= 2:
            keys.add(folded)
        if folded.startswith("the "):
            rest = folded[4:].strip()
            if len(rest) >= 2:
                keys.add(rest)
    return keys


def _alias_ids(source_id: str) -> set[str]:
    sid = (source_id or "").strip()
    if not sid:
        return set()
    out = {sid, catalog_stable_doc_id(sid)}
    lowered = sid.lower()
    if lowered != sid:
        out.add(catalog_stable_doc_id(lowered))
    if sid.startswith("se:"):
        path = sid[3:]
        if path:
            out.add(path)
            out.add(catalog_stable_doc_id(f"se-new:{path}"))
    return out


def _path_in_blob(source_id: str, blob: str) -> bool:
    if not blob or not source_id.startswith("se:"):
        return False
    path = source_id[3:].strip().lower()
    if len(path) >= 8 and path in blob:
        return True
    slug = path.rsplit("/", 1)[-1]
    return len(slug) >= 12 and slug in blob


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


def _read_json(path: Path) -> dict[str, Any] | None:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def _packaged_books() -> list[dict[str, Any]]:
    """Illustration packages on disk, keyed by the seeded ``se:`` doc id."""
    root = _ill_root()
    if not root.is_dir():
        return []
    books: list[dict[str, Any]] = []
    for child in root.iterdir():
        if not child.is_dir():
            continue
        mf = child / "manifest.json"
        if not mf.is_file():
            continue
        data = _read_json(mf)
        if not data:
            continue
        doc_id = str(data.get("doc_id") or "").strip()
        if not doc_id:
            continue
        books.append(
            {
                "doc_id": doc_id,
                "title": str(data.get("title") or ""),
                "title_zh": str(data.get("title_zh") or ""),
                "slug": str(data.get("slug") or child.name),
                "path": mf,
            }
        )
    return books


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
    for book in _packaged_books():
        if book["doc_id"] == doc_id:
            return book["path"]
    return None


def resolve_illustration_doc_id(
    doc_id: str,
    *,
    title: str = "",
    title_zh: str = "",
    source_path: str = "",
    source_label: str = "",
) -> str | None:
    """Map a shelf ``catalog_`` id, title, or source path onto a seeded package.

    Direct ``se:`` ids are returned when that package exists. Shelf downloads
    store ``catalog_<sha1>`` instead of the Standard Ebooks id, so the hash of
    each packaged ``doc_id`` (and the ``se-new:`` variant) is checked too.
    """
    books = _packaged_books()
    if not books:
        return None
    requested = (doc_id or "").strip()
    req_l = requested.lower()
    blob = "\n".join(
        part.strip().lower()
        for part in (requested, source_path, source_label)
        if part and str(part).strip()
    )

    if requested:
        for book in books:
            sid = str(book["doc_id"])
            aliases = _alias_ids(sid)
            if requested in aliases or req_l in {item.lower() for item in aliases}:
                return sid
        for book in books:
            sid = str(book["doc_id"])
            if _path_in_blob(sid, blob):
                return sid

    want = title_keys(title, title_zh)
    if not want:
        return None
    for book in books:
        sid = str(book["doc_id"])
        keys = title_keys(str(book.get("title") or ""), str(book.get("title_zh") or ""))
        keys |= title_keys(*_EXTRA_TITLES.get(sid, ()))
        if want & keys:
            return sid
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


def load_manifest(
    doc_id: str,
    *,
    title: str = "",
    title_zh: str = "",
    source_path: str = "",
    source_label: str = "",
) -> dict[str, Any] | None:
    requested = (doc_id or "").strip()
    path = _manifest_path_for_doc(requested) if requested else None
    if path is None:
        canonical = resolve_illustration_doc_id(
            requested,
            title=title,
            title_zh=title_zh,
            source_path=source_path,
            source_label=source_label,
        )
        if canonical and canonical != requested:
            path = _manifest_path_for_doc(canonical)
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