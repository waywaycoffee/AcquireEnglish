"""FastAPI 路由：/api/grammar/*

挂载方式（在 services/api/app/main.py 里两行）：

    from app.grammar_level.router import router as grammar_level_router
    app.include_router(grammar_level_router, prefix="/api")

鉴权：默认读 X-User-Id 头或 ?user_id=，只用于数据隔离。
接你现有登录时，把 current_user_id 换成 deps.get_current_user 即可，签名保持一致。
"""
from __future__ import annotations

import os
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field

from .lint import lint_sentence
from .service import GrammarService, PackError
from .writing import correct as writing_correct

router = APIRouter(prefix="/grammar", tags=["grammar-level"])
writing_router = APIRouter(prefix="/writing", tags=["writing"])

_DEFAULT_DATA = Path(__file__).resolve().parents[2] / "data" / "grammar_level"
_PACK_PATH = Path(os.getenv("GRAMMAR_PACK_PATH", _DEFAULT_DATA / "pack.live.json"))
_DB_PATH = Path(os.getenv("GRAMMAR_LEVEL_DB", _DEFAULT_DATA / "progress.db"))

_bearer = HTTPBearer(auto_error=False)
def _allow_user_header() -> bool:
    """本机测试/冒烟才允许用请求头冒充用户，线上必须走 JWT。

    每次调用时读环境变量，避免测试进程里导入顺序影响结果。
    """
    return os.getenv("GRAMMAR_ALLOW_USER_HEADER", "") == "1"

_service: GrammarService | None = None


def get_service() -> GrammarService:
    global _service
    if _service is None:
        try:
            _service = GrammarService(_PACK_PATH, _DB_PATH)
        except PackError as exc:
            raise HTTPException(status_code=500, detail=str(exc)) from exc
    return _service


def current_user_id(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    x_user_id: str | None = Header(default=None, alias="X-User-Id"),
    user_id: str | None = Query(default=None),
) -> str:
    """用户标识：线上只认 JWT 里的 email。

    `X-User-Id` / `?user_id=` 只在显式打开 `GRAMMAR_ALLOW_USER_HEADER=1` 时生效，
    供本机测试和接口冒烟使用；线上不设这个变量，避免任何人伪造别人的进度。
    """
    if _allow_user_header():
        explicit = (x_user_id or user_id or "").strip()
        if explicit:
            return explicit
    if credentials is not None and credentials.scheme.lower() == "bearer":
        try:
            from app.security import decode_access_token_full

            email, _session = decode_access_token_full(credentials.credentials)
            if email:
                return email
        except Exception:  # noqa: BLE001 - 解不开就当未登录
            pass
    if _allow_user_header():
        return "anon"
    raise HTTPException(status_code=401, detail="需要登录")


class LintIn(BaseModel):
    text: str = Field(min_length=1, max_length=5000)


class WritingIn(BaseModel):
    text: str = Field(min_length=1, max_length=8000)
    language: str = Field(default="en-US", max_length=16)


class SubmitIn(BaseModel):
    responses: dict[str, Any] = Field(default_factory=dict, description="item_id → 作答")
    hints_used: int = Field(default=0, ge=0, le=10)
    duration_s: int = Field(default=0, ge=0, le=3600)


@router.get("/path")
def grammar_path(
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    return svc.path(user_id)


@router.get("/level/{level_id}")
def grammar_level(
    level_id: str,
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    try:
        return svc.level_detail(user_id, level_id)
    except KeyError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@router.post("/level/{level_id}/submit")
def grammar_submit(
    level_id: str,
    body: SubmitIn,
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    try:
        return svc.submit(
            user_id, level_id, body.responses,
            hints_used=body.hints_used, duration_s=body.duration_s,
        )
    except KeyError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except LookupError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc


@router.post("/level/{level_id}/viewed")
def grammar_viewed(
    level_id: str,
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    try:
        return svc.mark_viewed(user_id, level_id)
    except KeyError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.get("/mastery")
def grammar_mastery(
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    return svc.mastery(user_id)


@router.get("/review")
def grammar_review(
    limit: int = Query(default=10, ge=1, le=30),
    user_id: str = Depends(current_user_id),
    svc: GrammarService = Depends(get_service),
) -> dict:
    return svc.review(user_id, limit)


@router.post("/lint")
def grammar_lint(body: LintIn) -> dict:
    """句子级提示：本地主谓一致 + Harper（若已配置 sidecar）。"""
    return lint_sentence(body.text)


@writing_router.post("/correct")
def writing_correct_endpoint(body: WritingIn) -> dict:
    """长文本批改：作文 / 段落。短句判题不要走这里。"""
    try:
        return writing_correct(body.text, body.language)
    except ValueError as exc:
        raise HTTPException(status_code=413, detail=str(exc)) from exc
