"""半自动试卷入库接口：扫描自己网盘目录，下载 PDF/MP3，清洗、传 OSS、可选拆卷。

不支持分享链接；只访问用户已绑定的 OpenList 挂载。
"""

from __future__ import annotations

from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.deps import get_current_user
from app.models import User, UserNetdiskBinding
from app.services.exam_ingest import import_papers, scan_folder
from app.services.openlist_client import OpenListClient, OpenListError
from app.services.oss_storage import oss_configured

router = APIRouter(prefix="/netdisk/exam", tags=["netdisk-exam"])

Provider = Literal["baidu", "quark", "aliyun", "pan115"]
_LABEL = {"baidu": "百度网盘", "quark": "夸克", "aliyun": "阿里云盘", "pan115": "115"}


class ExamScanIn(BaseModel):
    provider: Provider
    folder_path: str = Field(min_length=1, max_length=1024, description="网盘内相对目录，如 试卷/KET/2024")
    max_depth: int = Field(default=4, ge=1, le=8)
    audio_format: Literal["any", "mp3"] = Field(
        default="any", description="any=mp3/m4a/wav/aac；mp3=只认 .mp3"
    )


class ExamImportIn(ExamScanIn):
    exam_type: str | None = Field(default=None, max_length=32)
    year: str | None = Field(default=None, max_length=16)
    decompose: bool = True
    allow_ocr: bool = Field(default=True, description="扫描件是否自动 OCR")
    limit: int = Field(default=5, ge=1, le=20)
    offset: int = Field(default=0, ge=0)


def _audio_exts(payload: ExamScanIn) -> tuple[str, ...]:
    return ('.mp3',) if payload.audio_format == 'mp3' else ('.mp3', '.m4a', '.wav', '.aac')


def _require_openlist() -> None:
    if not settings.openlist_configured:
        raise HTTPException(503, "网盘导入未启用：服务端未配置 OpenList")


async def _mount_for(db: AsyncSession, user_id: int, provider: str) -> str:
    result = await db.execute(
        select(UserNetdiskBinding).where(
            UserNetdiskBinding.user_id == user_id,
            UserNetdiskBinding.provider == provider,
        )
    )
    row = result.scalar_one_or_none()
    if row is None:
        raise HTTPException(400, f"请先绑定{_LABEL.get(provider, provider)}")
    return row.openlist_mount_path


def _join(mount: str, rel: str) -> str:
    clean = (rel or '').replace('\\', '/').strip('/')
    if '..' in clean.split('/'):
        raise HTTPException(400, 'folder_path 不允许包含 ..')
    return f"/{mount.strip('/')}/{clean}".rstrip('/')



@router.post("/scan")
async def scan_exam_folder(
    payload: ExamScanIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    _require_openlist()
    mount = await _mount_for(db, user.id, payload.provider)
    root = _join(mount, payload.folder_path)
    try:
        groups = await scan_folder(
            OpenListClient(), root, max_depth=payload.max_depth,
            audio_exts=_audio_exts(payload),
        )
    except OpenListError as exc:
        raise HTTPException(400, str(exc))
    return {
        'ok': True,
        'root': root,
        'papers': len(groups),
        'with_audio': sum(1 for group in groups if group['audio_paths']),
        'groups': groups[:100],
        'truncated': len(groups) > 100,
        'oss_configured': oss_configured(),
    }


@router.post("/import")
async def import_exam_folder(
    payload: ExamImportIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> dict:
    _require_openlist()
    mount = await _mount_for(db, user.id, payload.provider)
    root = _join(mount, payload.folder_path)
    client = OpenListClient()
    try:
        groups = await scan_folder(
            client, root, max_depth=payload.max_depth, audio_exts=_audio_exts(payload),
        )
    except OpenListError as exc:
        raise HTTPException(400, str(exc))

    result = await import_papers(
        client,
        groups,
        exam_type=payload.exam_type,
        year=payload.year,
        decompose=payload.decompose,
        allow_ocr=payload.allow_ocr,
        limit=payload.limit,
        offset=payload.offset,
    )
    result['root'] = root
    result['ok'] = result['failed'] == 0
    result['oss_configured'] = oss_configured()
    result['next_offset'] = payload.offset + result['processed']
    result['has_more'] = result['next_offset'] < len(groups)
    return result
