"""赛季积分与榜单：4 周一个赛季，学习池为主榜，游戏池封顶 300 做副榜。

设计要点（见 design/season-ranking/spec.md）：
- 名次只认真实使用行为，游戏分不能盖过学习分。
- 所有写入走幂等键 user_id + day_key + kind + ref_id。
- 每类行为有日上限，学习池日上限 100、游戏池日上限 30。
- 时间边界统一按 UTC+8 归一，客户端只上报 event_time。
"""

from __future__ import annotations

from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import SeasonPointsEvent, SeasonStanding, User

# 好友 / 小组榜依赖社区模型；只跑基础服务的老环境可能还没有这些表，
# 缺了就退化成空榜，不让整个赛季接口起不来。
try:  # pragma: no cover - 依赖部署环境
    from app.models import CommunityFollow, CommunityStudyGroupMember
except ImportError:  # pragma: no cover
    CommunityFollow = None  # type: ignore[assignment]
    CommunityStudyGroupMember = None  # type: ignore[assignment]

TZ_CN = ZoneInfo("Asia/Shanghai")

DAILY_LEARN_CAP = 100
DAILY_GAME_CAP = 30
SEASON_GAME_CAP = 300
WEEKS_PER_SEASON = 4
STANDING_TTL = timedelta(minutes=10)
# 单日同类事件超过这个数量视为异常上报，直接丢弃（真实学习不可能达到）
MAX_EVENTS_PER_KIND_DAY = 400
# 同一分钟内计入的事件数达到该值标记 suspect（伪造批量上报的典型特征）
SUSPECT_MINUTE_EVENTS = 30

LEARN_KINDS: dict[str, dict] = {
    "review_card": {"points": 1, "day_cap": 60},
    "phrase_new": {"points": 3, "day_cap": 45},
    "grammar_level": {"stars": {3: 8, 2: 6, 1: 4}, "day_events": 3},
    "checkin": {"points": 5, "day_cap": 10},
    "listening": {"per_15min": 4, "day_cap": 20},
}

GAME_KINDS: dict[str, dict] = {
    "td_clear": {"points": 8, "first_only": True},
    "td_clear_3star": {"points": 4, "first_only": True},
    "pet_t2": {"points": 10, "first_only": True},
    "pet_t3": {"points": 20, "first_only": True},
}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def local_today(when: datetime | None = None) -> date:
    stamp = when or _now()
    return stamp.astimezone(TZ_CN).date()


def day_key(when: datetime | None = None) -> str:
    return local_today(when).isoformat()


def season_meta(today: date | None = None) -> dict:
    """按 ISO 周对齐：每 4 周一个赛季，week_no 1..4。"""
    d = today or local_today()
    iso_year, iso_week, _ = d.isocalendar()
    cycle = (iso_week - 1) // WEEKS_PER_SEASON + 1
    week_no = (iso_week - 1) % WEEKS_PER_SEASON + 1
    first_week = (cycle - 1) * WEEKS_PER_SEASON + 1
    start = date.fromisocalendar(iso_year, first_week, 1)
    end = start + timedelta(days=WEEKS_PER_SEASON * 7 - 1)
    season_id = f"S{iso_year}-C{cycle:02d}"
    return {
        "season_id": season_id,
        "week_no": week_no,
        "season_start": start.isoformat(),
        "season_end": end.isoformat(),
        "season_label": f"{start.isoformat()} ~ {end.isoformat()}",
        "week_start": (d - timedelta(days=d.isoweekday() - 1)).isoformat(),
        "days_left_in_season": (end - d).days,
        "days_left_in_week": (7 - d.isoweekday()) % 7,
    }


def _points_for(kind: str, stars: int | None, minutes: float | None) -> tuple[str, int] | None:
    """返回 (pool, points)；未知 kind 或参数不足返回 None。"""
    if kind in LEARN_KINDS:
        rule = LEARN_KINDS[kind]
        if kind == "grammar_level":
            star = min(3, max(1, int(stars or 1)))
            return "learn", rule["stars"][star]
        if kind == "listening":
            blocks = int((minutes or 0) // 15)
            if blocks <= 0:
                return None
            return "learn", rule["per_15min"] * blocks
        return "learn", int(rule["points"])
    if kind in GAME_KINDS:
        return "game", int(GAME_KINDS[kind]["points"])
    return None


def _day_used(rows: list[SeasonPointsEvent]) -> dict[str, int]:
    used: dict[str, int] = {}
    for row in rows:
        used[row.kind] = used.get(row.kind, 0) + int(row.points or 0)
    return used


async def _load_day_events(db: AsyncSession, user_id: int, key: str) -> list[SeasonPointsEvent]:
    return list(
        (
            await db.execute(
                select(SeasonPointsEvent).where(
                    SeasonPointsEvent.user_id == user_id,
                    SeasonPointsEvent.day_key == key,
                )
            )
        ).scalars()
    )


async def report_events(db: AsyncSession, user_id: int, events: list[dict]) -> dict:
    """批量上报，服务端计分；幂等、按类日上限、按池日上限。"""
    meta = season_meta()
    accepted = 0
    duplicates = 0
    rejected = 0
    granted = {"learn": 0, "game": 0}
    days_cache: dict[str, list[SeasonPointsEvent]] = {}

    for item in events:
        kind = str(item.get("kind") or "")
        ref_id = str(item.get("ref_id") or "")[:64]
        spec = _points_for(kind, item.get("stars"), item.get("minutes"))
        if spec is None or not ref_id:
            rejected += 1
            continue
        pool, points = spec
        event_time = item.get("event_time")
        when: datetime | None = None
        if isinstance(event_time, str) and event_time:
            try:
                when = datetime.fromisoformat(event_time.replace("Z", "+00:00"))
            except ValueError:
                when = None
        if when is not None and when.tzinfo is None:
            when = when.replace(tzinfo=TZ_CN)
        # 服务端归一：只接受“今天或昨天”，防止回填历史把往周分数改高
        key = day_key(when)
        today = local_today()
        key_date = date.fromisoformat(key)
        if key_date < today - timedelta(days=1):
            rejected += 1
            continue
        if key_date > today:
            key = today.isoformat()
        day_meta = season_meta(date.fromisoformat(key))

        same_day = days_cache.get(key)
        if same_day is None:
            same_day = await _load_day_events(db, user_id, key)
            days_cache[key] = same_day
        if any(e.kind == kind and e.ref_id == ref_id for e in same_day):
            duplicates += 1
            continue
        kind_events = sum(1 for e in same_day if e.kind == kind)
        if kind_events >= MAX_EVENTS_PER_KIND_DAY:
            rejected += 1
            continue

        used = _day_used(same_day)
        pool_today = sum(int(e.points or 0) for e in same_day if e.pool == pool)
        pool_cap = DAILY_LEARN_CAP if pool == "learn" else DAILY_GAME_CAP
        rule = LEARN_KINDS.get(kind) or GAME_KINDS.get(kind) or {}
        apply = points
        if "day_cap" in rule:
            apply = min(apply, max(0, int(rule["day_cap"]) - used.get(kind, 0)))
        if "day_events" in rule:
            apply = apply if kind_events < int(rule["day_events"]) else 0
        apply = min(apply, max(0, pool_cap - pool_today))
        if apply <= 0:
            rejected += 1
            continue

        row = SeasonPointsEvent(
            user_id=user_id,
            season_id=day_meta["season_id"],
            week_no=day_meta["week_no"],
            day_key=key,
            pool=pool,
            kind=kind,
            ref_id=ref_id,
            points=apply,
            event_time=when,
        )
        db.add(row)
        same_day.append(row)
        accepted += 1
        granted[pool] += apply

    await db.commit()
    await refresh_standings(db, meta["season_id"], force=True)
    return {
        "accepted": accepted,
        "duplicates": duplicates,
        "rejected": rejected,
        "granted": granted,
        "season": meta,
    }


async def _aggregate(
    db: AsyncSession, season_id: str, week_no: int
) -> dict[int, dict]:
    stmt = select(
        SeasonPointsEvent.user_id,
        SeasonPointsEvent.pool,
        func.sum(SeasonPointsEvent.points),
    ).where(SeasonPointsEvent.season_id == season_id)
    if week_no:
        stmt = stmt.where(SeasonPointsEvent.week_no == week_no)
    rows = (await db.execute(stmt.group_by(SeasonPointsEvent.user_id, SeasonPointsEvent.pool))).all()
    out: dict[int, dict] = {}
    for uid, pool, total in rows:
        entry = out.setdefault(uid, {"learn": 0, "game": 0})
        entry["learn" if pool == "learn" else "game"] += int(total or 0)
    return out


async def _suspects(db: AsyncSession, season_id: str) -> set[int]:
    """异常标记：同一分钟内计入超过 SUSPECT_MINUTE_EVENTS 条事件。

    真实复习节奏到不了 30 条/分钟；批量伪造上报的时间戳会挤在同一分钟。
    """
    rows = (
        await db.execute(
            select(
                SeasonPointsEvent.user_id,
                SeasonPointsEvent.event_time,
                SeasonPointsEvent.created_at,
            ).where(SeasonPointsEvent.season_id == season_id)
        )
    ).all()
    minutes: dict[tuple[int, str, str], int] = {}
    for uid, event_time, created_at in rows:
        stamp = event_time or created_at
        if stamp is None:
            continue
        if stamp.tzinfo is None:
            stamp = stamp.replace(tzinfo=timezone.utc)
        minute = stamp.astimezone(TZ_CN).strftime("%Y-%m-%d %H:%M")
        key = (uid, minute, "")
        minutes[key] = minutes.get(key, 0) + 1
    suspects = {uid for (uid, _minute, _pad), count in minutes.items() if count >= SUSPECT_MINUTE_EVENTS}
    return suspects


def _total(learn: int, game: int) -> int:
    return int(learn) + min(int(game), SEASON_GAME_CAP)


async def refresh_standings(
    db: AsyncSession, season_id: str, week_no: int | None = None, *, force: bool = False
) -> None:
    """重算名次表；week_no=None 重新物化本赛季所有周 + 赛季累计（week 0）。"""
    if week_no is None:
        weeks = [0] + list(range(1, WEEKS_PER_SEASON + 1))
    else:
        weeks = [0, week_no]
    suspects = await _suspects(db, season_id)
    for wk in weeks:
        agg = await _aggregate(db, season_id, wk)
        existing = {
            row.user_id: row
            for row in (
                await db.execute(
                    select(SeasonStanding).where(
                        SeasonStanding.season_id == season_id,
                        SeasonStanding.week_no == wk,
                    )
                )
            ).scalars()
        }
        for uid, entry in agg.items():
            learn, game = entry["learn"], entry["game"]
            total = _total(learn, game)
            row = existing.get(uid)
            if row is None:
                row = SeasonStanding(
                    season_id=season_id, week_no=wk, user_id=uid,
                    learn_points=learn, game_points=game, total=total,
                    suspect=uid in suspects,
                )
                db.add(row)
            else:
                if (
                    not force
                    and row.learn_points == learn
                    and row.game_points == game
                ):
                    continue
                row.learn_points = learn
                row.game_points = game
                row.total = total
                row.suspect = uid in suspects
        stale = [uid for uid in existing if uid not in agg]
        if stale:
            await db.execute(
                delete(SeasonStanding).where(
                    SeasonStanding.season_id == season_id,
                    SeasonStanding.week_no == wk,
                    SeasonStanding.user_id.in_(stale),
                )
            )
    await db.commit()


async def _ensure_fresh(db: AsyncSession, season_id: str) -> None:
    latest = (
        await db.execute(
            select(func.max(SeasonStanding.updated_at)).where(
                SeasonStanding.season_id == season_id
            )
        )
    ).scalar()
    if latest is None:
        await refresh_standings(db, season_id)
        return
    if latest.tzinfo is None:
        latest = latest.replace(tzinfo=timezone.utc)
    if _now() - latest > STANDING_TTL:
        await refresh_standings(db, season_id)


def _rank_of(rows: list[tuple[int, int]], uid: int, score: int) -> int:
    """同分同名次：分数比我高的人数 + 1。"""
    return sum(1 for _uid, total in rows if total > score) + 1


async def _standings_rows(
    db: AsyncSession, season_id: str, week_no: int
) -> list[tuple[int, int, int, int, bool]]:
    rows = (
        await db.execute(
            select(
                SeasonStanding.user_id,
                SeasonStanding.learn_points,
                SeasonStanding.game_points,
                SeasonStanding.total,
                SeasonStanding.suspect,
            ).where(
                SeasonStanding.season_id == season_id,
                SeasonStanding.week_no == week_no,
            )
        )
    ).all()
    return [(uid, learn, game, total, bool(sus)) for uid, learn, game, total, sus in rows]


async def my_status(db: AsyncSession, user_id: int) -> dict:
    meta = season_meta()
    await _ensure_fresh(db, meta["season_id"])
    out: dict = {"season": meta, "week": None, "season_total": None}
    for label, wk in (("week", meta["week_no"]), ("season_total", 0)):
        rows = await _standings_rows(db, meta["season_id"], wk)
        totals = [(uid, total) for uid, _l, _g, total, _s in rows]
        mine = next((r for r in rows if r[0] == user_id), None)
        learn, game, total, suspect = (mine[1], mine[2], mine[3], mine[4]) if mine else (0, 0, 0, False)
        out[label] = {
            "learn_points": learn,
            "game_points": game,
            "game_points_capped": min(game, SEASON_GAME_CAP),
            "total": total,
            "rank": _rank_of(totals, user_id, total) if total > 0 else None,
            "suspect": suspect,
            "daily_learn_cap": DAILY_LEARN_CAP,
            "daily_game_cap": DAILY_GAME_CAP,
            "season_game_cap": SEASON_GAME_CAP,
        }
    return out


def _scope_user_ids(db: AsyncSession, user_id: int, scope: str, group_id: int | None):
    if scope == "friends":
        if CommunityFollow is None:
            return select(User.id).where(User.id == -1)
        return select(CommunityFollow.target_id).where(CommunityFollow.user_id == user_id)
    if scope == "group":
        if CommunityStudyGroupMember is None:
            return select(User.id).where(User.id == -1)
        return select(CommunityStudyGroupMember.user_id).where(
            CommunityStudyGroupMember.group_id == group_id
        )
    return None


async def leaderboard(
    db: AsyncSession,
    user_id: int,
    *,
    scope: str = "global",
    range_: str = "week",
    page: int = 1,
    page_size: int = 20,
    group_id: int | None = None,
) -> dict:
    meta = season_meta()
    await _ensure_fresh(db, meta["season_id"])
    week_no = meta["week_no"] if range_ == "week" else 0
    rows = await _standings_rows(db, meta["season_id"], week_no)
    totals = [(uid, total) for uid, _l, _g, total, _s in rows]

    scope_ids: set[int] | None = None
    if scope == "friends":
        if CommunityFollow is None:
            scope_ids = {user_id}
        else:
            mine = {user_id}
            mine |= set((await db.execute(_scope_user_ids(db, user_id, "friends", None).union(
                select(CommunityFollow.user_id).where(CommunityFollow.target_id == user_id)
            ))).scalars())
            scope_ids = mine
    elif scope == "group":
        if not group_id:
            scope_ids = set()
        else:
            scope_ids = {user_id} | set(
                (await db.execute(_scope_user_ids(db, user_id, "group", group_id))).scalars()
            )

    filtered = [r for r in rows if scope_ids is None or r[0] in scope_ids]
    filtered.sort(key=lambda r: (-r[3], r[0]))
    page_size = max(1, min(50, page_size))
    page = max(1, page)

    users = {}
    if filtered:
        page_ids = [r[0] for r in filtered[(page - 1) * page_size : page * page_size]]
        nearby_ids: list[int] = []
        mine_total = next((t for uid, _l, _g, t, _s in filtered if uid == user_id), 0)
        if page_ids:
            # 附近的人：自己前后各 3 名
            my_index = next((i for i, r in enumerate(filtered) if r[0] == user_id), None)
            if my_index is not None:
                nearby_ids = [r[0] for r in filtered[max(0, my_index - 3) : my_index + 4]]
        ids = set(page_ids) | set(nearby_ids)
        if ids:
            users = {
                u.id: u
                for u in (await db.execute(select(User).where(User.id.in_(ids)))).scalars()
            }
        items = [
            {
                "rank": idx + 1 + (page - 1) * page_size,
                "user_id": uid,
                "display_name": (users.get(uid).display_name if users.get(uid) else None)
                or f"学员{uid}",
                "learn_points": learn,
                "game_points": min(game, SEASON_GAME_CAP),
                "total": total,
                "suspect": suspect,
                "is_me": uid == user_id,
            }
            for idx, (uid, learn, game, total, suspect) in enumerate(
                filtered[(page - 1) * page_size : page * page_size]
            )
        ]
        nearby = [
            {
                "rank": next(i for i, r in enumerate(filtered) if r[0] == uid) + 1,
                "user_id": uid,
                "display_name": (users.get(uid).display_name if users.get(uid) else None)
                or f"学员{uid}",
                "total": total,
                "is_me": uid == user_id,
            }
            for uid, _l, _g, total, _s in filtered
            if uid in set(nearby_ids)
        ]
        nearby.sort(key=lambda r: r["rank"])
    else:
        items, nearby, mine_total = [], [], 0

    return {
        "season": meta,
        "scope": scope,
        "range": range_,
        "week_no": week_no,
        "page": page,
        "page_size": page_size,
        "total_players": len(filtered),
        "items": items,
        "nearby": nearby,
        "me_total": mine_total,
    }


async def history(db: AsyncSession, user_id: int, limit: int = 6) -> dict:
    rows = (
        await db.execute(
            select(SeasonPointsEvent.season_id, SeasonPointsEvent.pool, func.sum(SeasonPointsEvent.points))
            .where(SeasonPointsEvent.user_id == user_id)
            .group_by(SeasonPointsEvent.season_id, SeasonPointsEvent.pool)
        )
    ).all()
    buckets: dict[str, dict] = {}
    for season_id, pool, total in rows:
        entry = buckets.setdefault(season_id, {"learn": 0, "game": 0})
        entry["learn" if pool == "learn" else "game"] += int(total or 0)
    ordered = sorted(buckets.items(), reverse=True)[: max(1, limit)]
    return {
        "seasons": [
            {
                "season_id": season_id,
                "learn_points": entry["learn"],
                "game_points": min(entry["game"], SEASON_GAME_CAP),
                "total": _total(entry["learn"], entry["game"]),
            }
            for season_id, entry in ordered
        ]
    }
