"""Grammar knowledge-graph content (grammar-club) served from ECS on demand.

Outline is small; chapter section details load only when the client expands a chapter.
Full book prose is never shipped to the APK.
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path

from fastapi import APIRouter, HTTPException, Query

router = APIRouter(prefix="/grammar/graph", tags=["grammar-graph"])

_DATA_ROOT = Path(__file__).resolve().parents[2] / "data" / "grammar_club"


def _outline_path() -> Path:
    return _DATA_ROOT / "outline.json"


def _knowledge_path() -> Path:
    return _DATA_ROOT / "knowledge.json"


def _chapter_path(chapter: int) -> Path:
    return _DATA_ROOT / "chapters" / f"{chapter:02d}.json"


@lru_cache(maxsize=1)
def _load_outline() -> dict:
    path = _outline_path()
    if not path.is_file():
        raise FileNotFoundError(str(path))
    return json.loads(path.read_text(encoding="utf-8"))


@lru_cache(maxsize=1)
def _load_knowledge() -> dict:
    path = _knowledge_path()
    if not path.is_file():
        raise FileNotFoundError(str(path))
    return json.loads(path.read_text(encoding="utf-8"))


@lru_cache(maxsize=32)
def _load_chapter(chapter: int) -> dict:
    path = _chapter_path(chapter)
    if not path.is_file():
        raise FileNotFoundError(str(path))
    return json.loads(path.read_text(encoding="utf-8"))


@router.get("/knowledge")
def grammar_graph_knowledge() -> dict:
    """Curriculum node list: level / depends_on / tags / brief (no book prose)."""
    try:
        return _load_knowledge()
    except FileNotFoundError as exc:
        raise HTTPException(status_code=503, detail="语法图谱暂未开通") from exc


@router.get("/outline")
def grammar_graph_outline() -> dict:
    """Trunk + branches + chapter stubs for expandable tree (no section examples)."""
    try:
        data = _load_outline()
    except FileNotFoundError as exc:
        raise HTTPException(status_code=503, detail="语法图谱暂未开通") from exc
    return data


@router.get("/chapters/{chapter}")
def grammar_graph_chapter(chapter: int) -> dict:
    """Expand one chapter: section leaves + short system examples."""
    if chapter < 1 or chapter > 22:
        raise HTTPException(status_code=404, detail="章节不存在")
    try:
        data = _load_chapter(chapter)
    except FileNotFoundError as exc:
        raise HTTPException(status_code=503, detail="语法图谱暂未开通") from exc
    return data


@router.get("/nodes/{node_id}")
def grammar_graph_node(node_id: str, chapter: int | None = Query(default=None)) -> dict:
    """Fetch a single section/chapter node (lazy leaf open)."""
    node_id = (node_id or "").strip()
    if not node_id:
        raise HTTPException(status_code=404, detail="节点不存在")

    if node_id.startswith("club.ch") and len(node_id) >= 9 and chapter is None:
        try:
            chapter = int(node_id[7:9])
        except ValueError:
            chapter = None

    if chapter is not None:
        try:
            payload = _load_chapter(chapter)
        except FileNotFoundError as exc:
            raise HTTPException(status_code=503, detail="语法图谱暂未开通") from exc
        if payload.get("id") == node_id:
            return {
                "id": payload["id"],
                "titleZh": payload.get("titleZh"),
                "kind": "chapter",
                "chapter": chapter,
                "children": payload.get("children") or [],
            }
        for child in payload.get("children") or []:
            if child.get("id") == node_id:
                return child
        raise HTTPException(status_code=404, detail="节点不存在")

    try:
        outline = _load_outline()
    except FileNotFoundError as exc:
        raise HTTPException(status_code=503, detail="语法图谱暂未开通") from exc
    for node in outline.get("nodes") or []:
        if node.get("id") == node_id:
            return node
    raise HTTPException(status_code=404, detail="节点不存在")
