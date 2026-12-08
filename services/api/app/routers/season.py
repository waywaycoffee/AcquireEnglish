"""赛季与排行榜接口。

GET  /api/season/current      当前赛季、我的周榜/赛季榜分数与名次
GET  /api/season/leaderboard  榜单分页（全服 / 好友 / 学习小组）
POST /api/season/report       客户端批量上报学习与游戏行为（幂等）
GET  /api/season/history      往季成绩
"""

from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.deps import get_current_user
from app.models import User
from app.services import season as svc

router = APIRouter(prefix="/season", tags=["season"])


class SeasonEventIn(BaseModel):
    kind: str = Field(max_length=32)
    ref_id: str = Field(max_length=64)
    event_time: str | None = Field(default=None, max_length=40)
    stars: int | None = Field(default=None, ge=1, le=3)
    minutes: float | None = Field(default=None, ge=0, le=1440)


class SeasonReportIn(BaseModel):
    events: list[SeasonEventIn] = Field(default_factory=list, max_length=200)


@router.get("/current")
async def current(user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    return await svc.my_status(db, user.id)


@router.get("/leaderboard")
async def leaderboard(
    scope: Literal["global", "friends", "group"] = "global",
    range_: Literal["week", "season"] = Query("week", alias="range"),
    page: int = Query(1, ge=1, le=50),
    page_size: int = Query(20, ge=1, le=50),
    group_id: int | None = Query(None, ge=1),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if scope == "group" and not group_id:
        raise HTTPException(400, "group 榜需要 group_id")
    return await svc.leaderboard(
        db, user.id, scope=scope, range_=range_, page=page, page_size=page_size, group_id=group_id
    )


@router.post("/report")
async def report(
    payload: SeasonReportIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await svc.report_events(db, user.id, [e.model_dump() for e in payload.events])


@router.get("/history")
async def history(
    limit: int = Query(6, ge=1, le=24),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    return await svc.history(db, user.id, limit=limit)
