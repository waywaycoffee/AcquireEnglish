"""Reserve new page analyses in the usage ledger before contacting the provider."""

from __future__ import annotations

import asyncio
from dataclasses import dataclass
from datetime import datetime, timezone
import logging
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy import func, select, text, update

from app.config import settings
from app.database import SessionLocal
from app.models import ApiUsageEvent
from app.services import api_usage

log = logging.getLogger(__name__)
_MODULE = "reading_vision"
_DAY_ZONE = ZoneInfo("Asia/Shanghai")


@dataclass
class Attempt:
    id: int
    model: str
    tokens: tuple[int, int] | None = None

    def measure(self, response: Any) -> None:
        usage = response.get("usage") if isinstance(response, dict) else None
        if not isinstance(usage, dict):
            return
        counts = (usage.get("prompt_tokens"), usage.get("completion_tokens"))
        if all(type(n) is int and 0 <= n < 10_000_000 for n in counts):
            self.tokens = counts


async def _reserve(user_id: int, model: str) -> Attempt | None:
    async with SessionLocal() as db, db.begin():
        # Serialize check+insert across API workers. Release before inference.
        dialect = db.get_bind().dialect.name
        if dialect == "postgresql":
            await db.execute(text("SELECT pg_advisory_xact_lock(78249, 206)"))
        elif dialect == "sqlite":
            await db.execute(text("BEGIN IMMEDIATE"))
        else:
            raise RuntimeError("Unsupported usage ledger")
        now = datetime.now(timezone.utc)
        start, end = api_usage.china_day_bounds(now.astimezone(_DAY_ZONE).date())
        total, personal = (await db.execute(
            select(func.count(), func.count().filter(ApiUsageEvent.user_id == user_id))
            .select_from(ApiUsageEvent)
            .where(
                ApiUsageEvent.module == _MODULE,
                ApiUsageEvent.client_event_id.is_(None),
                ApiUsageEvent.created_at >= start,
                ApiUsageEvent.created_at < end,
            )
        )).one()
        if (total >= settings.tapbook_vision_daily_total
                or personal >= settings.tapbook_vision_daily_per_user):
            return None
        row = await api_usage.record_usage(
            db, user_id=user_id, module=_MODULE, kind="scene_vl", provider="dashscope",
            model=model, note="reserved", commit=False,
        )
        if row is None:
            raise RuntimeError("Missing usage reservation")
        row.created_at = now
        await db.flush()
        return Attempt(row.id, model)


async def reserve(user_id: int, model: str) -> Attempt | None:
    if user_id <= 0 or min(settings.tapbook_vision_daily_total,
                            settings.tapbook_vision_daily_per_user) <= 0:
        return None
    try:
        return await asyncio.wait_for(_reserve(user_id, model), 1.5)
    except Exception as exc:
        # If accounting is offline, cached pages and text lessons still work.
        log.warning("TapBook vision reservation unavailable (%s)", type(exc).__name__)
        return None


async def _settle(attempt: Attempt, status: str) -> None:
    # A timeout may already have cost money, so keep the attempted call.
    values: dict[str, Any] = {"note": status}
    if attempt.tokens is not None:
        prompt, completion = attempt.tokens
        usd = api_usage.estimate_cost_usd(
            model=attempt.model, prompt_tokens=prompt, completion_tokens=completion,
            kind="scene_vl",
        )
        values.update(prompt_tokens=prompt, completion_tokens=completion,
                      cost_usd=usd, cost_cny=usd * api_usage.USD_TO_CNY)
    else:
        values["note"] += ":usage_unknown"
    async with SessionLocal() as db, db.begin():
        await db.execute(update(ApiUsageEvent).where(
            ApiUsageEvent.id == attempt.id, ApiUsageEvent.module == _MODULE
        ).values(**values))


async def settle(attempt: Attempt, status: str) -> None:
    try:
        await asyncio.wait_for(_settle(attempt, status), 1.5)
    except Exception as exc:
        log.warning("TapBook vision settlement unavailable (%s)", type(exc).__name__)
