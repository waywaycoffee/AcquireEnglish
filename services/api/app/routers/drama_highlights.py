"""List OSS-hosted drama highlight clips for the mobile Drama hub."""

from __future__ import annotations

from fastapi import APIRouter, Query

from app.services import drama_highlights as svc

router = APIRouter(prefix="/drama", tags=["drama-highlights"])


@router.get("/highlights")
async def list_drama_highlights(
    series: str = Query(
        "desperate-housewives",
        min_length=2,
        max_length=64,
        description="Published series slug, e.g. desperate-housewives",
    ),
) -> dict:
    clips = svc.list_clips(series_slug=series)
    meta = svc.catalog_meta()
    return {
        "series_slug": (series or "").strip().lower(),
        "version": meta.get("version"),
        "clips": clips,
    }