import asyncio
import base64
import binascii
import time
from collections import defaultdict, deque
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, Field
from app.config import settings
from app.deps import get_current_user
from app.models import User
from app.services.tencent_soe import evaluate
from app.services.tencent_soe_v2 import evaluate as evaluate_v2

router = APIRouter(prefix='/pronunciation', tags=['pronunciation'])
_limits = defaultdict(deque)
# SOE calls are IO-bound: the old cap of 4 made requests queue behind each other.
_slots = asyncio.Semaphore(12)
_MAX_PCM = 1_920_000
_MIN_PCM = 6400
_RATE_LIMIT = 30


class Recording(BaseModel):
    reference: str = Field(min_length=1, max_length=500)
    pcm_base64: str = Field(min_length=1, max_length=2_600_000)


def _check_rate(user_id: int) -> None:
    recent = _limits[user_id]
    now = time.monotonic()
    while recent and now - recent[0] > 60:
        recent.popleft()
    if len(recent) >= _RATE_LIMIT:
        raise HTTPException(429, '评测请求过于频繁，请稍后重试')
    recent.append(now)


def _check_payload(reference: str, pcm: bytes) -> str:
    if not settings.tencent_soe_secret_id or not settings.tencent_soe_secret_key:
        raise HTTPException(503, '腾讯云评测尚未配置，请联系管理员')
    ref = reference.strip()
    if not ref or len(ref.split()) > 30:
        raise HTTPException(422, '每次请朗读一个单词或不超过30词的句子')
    if len(pcm) % 2 or not _MIN_PCM <= len(pcm) <= _MAX_PCM:
        raise HTTPException(422, '录音必须为16kHz、16位单声道PCM，时长0.2至60秒')
    return ref


async def _run(pcm: bytes, reference: str, user: User) -> dict:
    ref = _check_payload(reference, pcm)
    _check_rate(user.id)
    try:
        await asyncio.wait_for(_slots.acquire(), timeout=2)
    except TimeoutError as exc:
        raise HTTPException(429, '评测繁忙，请稍后重试') from exc
    try:
        async with asyncio.timeout(10):
            if settings.tencent_soe_app_id:
                return await evaluate_v2(
                    settings.tencent_soe_app_id,
                    settings.tencent_soe_secret_id,
                    settings.tencent_soe_secret_key,
                    pcm,
                    ref,
                )
            return await evaluate(
                settings.tencent_soe_secret_id,
                settings.tencent_soe_secret_key,
                pcm,
                ref,
            )
    except TimeoutError as exc:
        raise HTTPException(504, '腾讯云评测超时，请稍后重试') from exc
    except ValueError as exc:
        raise HTTPException(502, '腾讯云评测未成功（' + str(exc)[:80] + '），请管理员检查服务开通与权限')
    except Exception:
        raise HTTPException(502, '腾讯云评测暂时不可用，请稍后重试')
    finally:
        _slots.release()


@router.get('/status')
async def status(response: Response, user: User = Depends(get_current_user)):
    response.headers['Cache-Control'] = 'no-store'
    return {
        'configured': bool(settings.tencent_soe_secret_id and settings.tencent_soe_secret_key),
        'provider': 'tencent-soe',
    }


@router.post('/evaluate')
async def assess(body: Recording, user: User = Depends(get_current_user)):
    try:
        pcm = base64.b64decode(body.pcm_base64, validate=True)
    except (ValueError, binascii.Error):
        raise HTTPException(422, '录音格式无效')
    return await _run(pcm, body.reference, user)


@router.post('/evaluate-audio')
async def assess_audio(request: Request, reference: str, user: User = Depends(get_current_user)):
    """Raw PCM16 upload: skips base64, 33% smaller body and no client-side encode."""
    pcm = bytearray()
    async for chunk in request.stream():
        if len(pcm) + len(chunk) > _MAX_PCM:
            raise HTTPException(413, '录音超过 60 秒，请缩短后重试')
        pcm.extend(chunk)
    return await _run(bytes(pcm), reference, user)
