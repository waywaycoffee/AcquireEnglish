"""Unified learn-loop (PRD M4): events → level / FSRS stub / today completion."""

from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import (
    DhReadRecord,
    LearnEvent,
    QuizItemRow,
    TutorSessionRow,
    UserLearningGoal,
    UserLevelRow,
)

# Six dimensions (PRD §8.4). Scores are 0–100 App-internal estimates.
LEVEL_DIMENSIONS = (
    "vocab",
    "listening",
    "reading",
    "speaking",
    "writing",
    "grammar",
)

# Exam goal → target scores per dimension (not auto-inferred; user confirms).
GOAL_TARGETS: dict[str, dict[str, float]] = {
    "zhongkao": {
        "vocab": 55,
        "listening": 55,
        "reading": 55,
        "speaking": 45,
        "writing": 50,
        "grammar": 60,
    },
    "gaokao": {
        "vocab": 70,
        "listening": 70,
        "reading": 72,
        "speaking": 55,
        "writing": 68,
        "grammar": 75,
    },
    "cet4": {
        "vocab": 68,
        "listening": 68,
        "reading": 70,
        "speaking": 55,
        "writing": 65,
        "grammar": 70,
    },
    "cet6": {
        "vocab": 78,
        "listening": 78,
        "reading": 80,
        "speaking": 65,
        "writing": 75,
        "grammar": 80,
    },
    "ielts": {
        "vocab": 82,
        "listening": 82,
        "reading": 82,
        "speaking": 80,
        "writing": 80,
        "grammar": 78,
    },
    "toefl": {
        "vocab": 82,
        "listening": 85,
        "reading": 85,
        "speaking": 80,
        "writing": 80,
        "grammar": 78,
    },
    "ket": {
        "vocab": 45,
        "listening": 45,
        "reading": 45,
        "speaking": 45,
        "writing": 40,
        "grammar": 45,
    },
    "pet": {
        "vocab": 55,
        "listening": 55,
        "reading": 55,
        "speaking": 55,
        "writing": 50,
        "grammar": 55,
    },
    "fce": {
        "vocab": 70,
        "listening": 70,
        "reading": 70,
        "speaking": 68,
        "writing": 68,
        "grammar": 70,
    },
}

GOAL_CATALOG = [
    {"code": "zhongkao", "title": "中考", "stage": "junior"},
    {"code": "gaokao", "title": "高考", "stage": "senior"},
    {"code": "cet4", "title": "大学英语四级", "stage": "cet"},
    {"code": "cet6", "title": "大学英语六级", "stage": "cet"},
    {"code": "ket", "title": "KET", "stage": "cambridge"},
    {"code": "pet", "title": "PET", "stage": "cambridge"},
    {"code": "fce", "title": "FCE", "stage": "cambridge"},
    {"code": "ielts", "title": "雅思", "stage": "intl"},
    {"code": "toefl", "title": "托福", "stage": "intl"},
]

# Event type → (dimension, delta weight)
_EVENT_LEVEL_HINT: dict[str, tuple[str, float]] = {
    "dh_read_score": ("speaking", 1.0),
    "dh_node_complete": ("speaking", 0.4),
    "dh_session_complete": ("speaking", 0.6),
    "tutor_session_start": ("reading", 0.2),
    "tutor_ask": ("reading", 0.5),
    "tutor_quiz_generated": ("grammar", 0.5),
    "tutor_quiz_answered": ("grammar", 1.0),
    "tutor_word_marked": ("vocab", 0.8),
    "tutor_note_saved": ("writing", 0.5),
    "reading_explain": ("reading", 0.6),
    # Word-card film/teaching clip first complete (strategy A).
    "video_context_study": ("vocab", 0.7),
    # 词书连载漫剧读完一章（目标词回流）。
    "serial_chapter_complete": ("vocab", 0.8),
    "serial_chapter_word_tap": ("vocab", 0.3),
    # Per-dimension payload; see _apply_level_update level_probe branch.
    "level_probe": ("reading", 1.25),
  # Video / player meaningful listen (completion_ratio in payload).
    "meaningful_listen": ("listening", 0.85),
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(dt: datetime) -> datetime:
    """Normalize DB datetimes to UTC.

    SQLite often returns naive timestamps for ``DateTime(timezone=True)``
    columns even when values were written as UTC (``func.now()`` /
    ``_utcnow()``). Treat naive values as UTC so CST (+8) mornings do not
    shift events onto the previous UTC calendar day.
    """
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def new_event_id() -> str:
    return uuid.uuid4().hex


async def ingest_event(
    db: AsyncSession,
    *,
    user_id: int,
    module: str,
    event_type: str,
    payload: dict[str, Any] | None = None,
    event_id: str | None = None,
) -> dict[str, Any]:
    eid = (event_id or "").strip() or new_event_id()
    existing = (
        await db.execute(select(LearnEvent).where(LearnEvent.event_id == eid))
    ).scalar_one_or_none()
    if existing is not None:
        return {
            "event_id": existing.event_id,
            "deduped": True,
            "module": existing.module,
            "event_type": existing.event_type,
        }

    row = LearnEvent(
        event_id=eid,
        user_id=user_id,
        module=(module or "misc").strip()[:32],
        event_type=(event_type or "unknown").strip()[:64],
        payload_json=json.dumps(payload or {}, ensure_ascii=False),
        created_at=_utcnow(),
    )
    db.add(row)
    await _apply_level_update(db, user_id=user_id, event_type=event_type, payload=payload or {})
    await db.commit()
    await db.refresh(row)
    return {
        "event_id": row.event_id,
        "deduped": False,
        "module": row.module,
        "event_type": row.event_type,
        "created_at": row.created_at.isoformat() if row.created_at else None,
        "fsrs_hint": _fsrs_hint(event_type, payload or {}),
    }


def _fsrs_hint(event_type: str, payload: dict[str, Any]) -> dict[str, Any] | None:
    """Stub fan-out for device/cloud FSRS (PRD M4). Client may upsert locally."""
    lemma = str(payload.get("lemma") or payload.get("word") or "").strip()
    material = str(payload.get("material_id") or "").strip()
    if event_type == "tutor_word_marked" and (lemma or material):
        return {
            "action": "upsert_review",
            "lemma": lemma or material,
            "grade": "good" if float(payload.get("score") or 80) >= 70 else "hard",
            "source": event_type,
        }
    if event_type == "tutor_quiz_answered":
        correct = bool(payload.get("correct"))
        return {
            "action": "upsert_review",
            "lemma": lemma or material or str(payload.get("item_id") or "quiz"),
            "grade": "good" if correct else "again",
            "source": event_type,
        }
    if event_type == "video_context_study" and lemma:
        return {
            "action": "upsert_review",
            "lemma": lemma,
            "grade": "good",
            "source": event_type,
        }
    if event_type == "serial_chapter_complete":
        lemmas = payload.get("lemmas") or payload.get("words") or []
        if isinstance(lemmas, list) and lemmas:
            return {
                "action": "upsert_review_batch",
                "lemmas": [str(x).strip().lower() for x in lemmas if str(x).strip()],
                "grade": "good",
                "source": event_type,
            }
        if lemma:
            return {
                "action": "upsert_review",
                "lemma": lemma,
                "grade": "good",
                "source": event_type,
            }
    if event_type == "serial_chapter_word_tap" and lemma:
        return {
            "action": "upsert_review",
            "lemma": lemma,
            "grade": "good",
            "source": event_type,
        }
    return None


async def _ensure_level_rows(db: AsyncSession, user_id: int) -> list[UserLevelRow]:
    rows = (
        await db.execute(select(UserLevelRow).where(UserLevelRow.user_id == user_id))
    ).scalars().all()
    by_dim = {r.dimension: r for r in rows}
    created = False
    for dim in LEVEL_DIMENSIONS:
        if dim not in by_dim:
            row = UserLevelRow(
                user_id=user_id,
                dimension=dim,
                score=50.0,
                confidence=0.2,
                sample_count=0,
            )
            db.add(row)
            by_dim[dim] = row
            created = True
    if created:
        await db.flush()
    return list(by_dim.values())


async def _apply_level_update(
    db: AsyncSession,
    *,
    user_id: int,
    event_type: str,
    payload: dict[str, Any],
) -> None:
    probe = event_type == "level_probe"
    if probe:
        dim = str(payload.get("dimension") or "").strip().lower()
        if dim not in LEVEL_DIMENSIONS:
            return
        try:
            weight = float(payload.get("probe_weight") or 1.25)
        except (TypeError, ValueError):
            weight = 1.25
    else:
        hint = _EVENT_LEVEL_HINT.get(event_type)
        if hint is None:
            return
        dim, weight = hint
    rows = await _ensure_level_rows(db, user_id)
    row = next((r for r in rows if r.dimension == dim), None)
    if row is None:
        return
    if event_type == "meaningful_listen":
        try:
            ratio = float(
                payload.get("completion_ratio")
                or payload.get("ratio")
                or 0.65
            )
        except (TypeError, ValueError):
            ratio = 0.65
        ratio = max(0.0, min(1.0, ratio))
        observed = 52.0 + ratio * 38.0
    elif (score_in := payload.get("score")) is not None:
        try:
            observed = float(score_in)
        except (TypeError, ValueError):
            observed = 70.0 if payload.get("correct", True) else 40.0
    elif "correct" in payload:
        observed = 85.0 if payload.get("correct") else 35.0
    else:
        observed = 70.0
    observed = max(0.0, min(100.0, observed))
    n = int(row.sample_count or 0)
    if probe:
        alpha = min(0.48, 0.18 + weight * 0.12)
    else:
        alpha = min(0.35, 0.12 + weight * 0.08)
    if n == 0:
        row.score = observed
    else:
        row.score = (1 - alpha) * float(row.score) + alpha * observed
    row.sample_count = n + 1
    # Confidence climbs with samples; cap below 1.0.
    row.confidence = min(0.95, 0.2 + 0.08 * row.sample_count)
    goal = await get_goal(db, user_id)
    if goal and goal.get("goal_code"):
        row.goal_code = str(goal["goal_code"])


async def get_levels(db: AsyncSession, user_id: int) -> dict[str, Any]:
    rows = await _ensure_level_rows(db, user_id)
    await db.commit()
    goal = await get_goal(db, user_id)
    goal_code = str((goal or {}).get("goal_code") or "")
    targets = GOAL_TARGETS.get(goal_code, {})
    items = []
    for row in sorted(rows, key=lambda r: LEVEL_DIMENSIONS.index(r.dimension) if r.dimension in LEVEL_DIMENSIONS else 99):
        conf = float(row.confidence or 0)
        items.append(
            {
                "dimension": row.dimension,
                "score": round(float(row.score or 0), 1),
                "confidence": round(conf, 3),
                "sample_count": int(row.sample_count or 0),
                "assessing": conf < 0.6,
                "target": targets.get(row.dimension),
            }
        )
    return {
        "dimensions": items,
        "goal_code": goal_code,
        "goal_confirmed": bool((goal or {}).get("confirmed")),
        # M4–M5 gray: clients must not show numbers unless feature flag on.
        "viz_allowed": False,
    }


async def get_goal(db: AsyncSession, user_id: int) -> dict[str, Any] | None:
    row = (
        await db.execute(
            select(UserLearningGoal).where(UserLearningGoal.user_id == user_id)
        )
    ).scalar_one_or_none()
    if row is None:
        return None
    return {
        "suggested_goal_code": row.suggested_goal_code or "",
        "goal_code": row.goal_code or "",
        "confirmed": bool(row.confirmed),
        "locked_by_parent": bool(row.locked_by_parent),
        "stage": row.stage or "",
        "grade": row.grade or "",
        "targets": GOAL_TARGETS.get(row.goal_code or "", {}),
    }


async def set_goal(
    db: AsyncSession,
    *,
    user_id: int,
    goal_code: str,
    confirmed: bool = True,
    stage: str = "",
    grade: str = "",
    suggested_goal_code: str | None = None,
    locked_by_parent: bool = False,
) -> dict[str, Any]:
    code = (goal_code or "").strip().lower()
    if code and code not in GOAL_TARGETS:
        raise ValueError(f"unknown_goal:{code}")
    row = (
        await db.execute(
            select(UserLearningGoal).where(UserLearningGoal.user_id == user_id)
        )
    ).scalar_one_or_none()
    if row is None:
        row = UserLearningGoal(user_id=user_id)
        db.add(row)
    if locked_by_parent and row.locked_by_parent:
        # Parent lock: child cannot change confirmed goal.
        if confirmed and code != (row.goal_code or ""):
            raise PermissionError("goal_locked_by_parent")
    row.goal_code = code
    row.confirmed = 1 if confirmed and code else 0
    if suggested_goal_code is not None:
        row.suggested_goal_code = suggested_goal_code.strip().lower()[:32]
    row.locked_by_parent = 1 if locked_by_parent else int(row.locked_by_parent or 0)
    if stage:
        row.stage = stage[:32]
    if grade:
        row.grade = grade[:32]
    # Stamp goal_code onto level rows for recommendation join.
    levels = await _ensure_level_rows(db, user_id)
    for lvl in levels:
        lvl.goal_code = code
    await db.commit()
    return await get_goal(db, user_id) or {}


async def upsert_dh_read(
    db: AsyncSession,
    *,
    user_id: int,
    script_id: str,
    node_id: str,
    score: float,
    is_passed: bool,
) -> dict[str, Any]:
    row = (
        await db.execute(
            select(DhReadRecord).where(
                DhReadRecord.user_id == user_id,
                DhReadRecord.script_id == script_id,
                DhReadRecord.node_id == node_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        row = DhReadRecord(
            user_id=user_id,
            script_id=script_id,
            node_id=node_id,
            score=score,
            is_passed=1 if is_passed else 0,
            attempts=1,
        )
        db.add(row)
    else:
        row.attempts = int(row.attempts or 0) + 1
        if score >= float(row.score or 0):
            row.score = score
            row.is_passed = 1 if is_passed else int(row.is_passed or 0)
        elif is_passed and not row.is_passed:
            row.is_passed = 1
    await db.flush()
    return {
        "script_id": script_id,
        "node_id": node_id,
        "score": float(row.score or 0),
        "is_passed": bool(row.is_passed),
        "attempts": int(row.attempts or 0),
    }


async def resolve_tutor_memory_excerpt(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str = "",
) -> str:
    """Pull DeepTutor L2/chat excerpt once per session (cached in meta_json)."""
    from app.services import deeptutor

    if session_id:
        cached = await tutor_memory_excerpt(
            db, user_id=user_id, session_id=session_id
        )
        if cached:
            return cached
    excerpt = await deeptutor.fetch_learner_memory_excerpt(user_id)
    if session_id and excerpt:
        try:
            await touch_tutor_session(
                db,
                user_id=user_id,
                session_id=session_id,
                turns_delta=0,
                meta_patch={"deeptutor_memory_excerpt": excerpt[:2000]},
            )
        except KeyError:
            pass
    return excerpt


async def start_tutor_session(
    db: AsyncSession,
    *,
    user_id: int,
    material_id: str = "",
    intent: str = "general",
    meta: dict[str, Any] | None = None,
    fetch_memory: bool = True,
) -> dict[str, Any]:
    from app.services import deeptutor

    sid = uuid.uuid4().hex
    session_meta = dict(meta or {})
    excerpt = await deeptutor.fetch_learner_memory_excerpt(user_id) if fetch_memory else ""
    if excerpt:
        session_meta["deeptutor_memory_excerpt"] = excerpt[:2000]
    row = TutorSessionRow(
        session_id=sid,
        user_id=user_id,
        material_id=(material_id or "")[:120],
        intent=(intent or "general")[:64],
        turns=0,
        meta_json=json.dumps(session_meta, ensure_ascii=False),
    )
    db.add(row)
    await ingest_event(
        db,
        user_id=user_id,
        module="tutor",
        event_type="tutor_session_start",
        payload={
            "session_id": sid,
            "material_id": material_id,
            "intent": intent,
        },
        event_id=f"tutor_start_{sid}",
    )
    return {
        "session_id": sid,
        "material_id": material_id,
        "intent": intent,
        "turns": 0,
    }


async def touch_tutor_session(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    turns_delta: int = 1,
    meta_patch: dict[str, Any] | None = None,
) -> dict[str, Any]:
    row = (
        await db.execute(
            select(TutorSessionRow).where(
                TutorSessionRow.session_id == session_id,
                TutorSessionRow.user_id == user_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        raise KeyError("tutor_session")
    row.turns = int(row.turns or 0) + max(0, turns_delta)
    if meta_patch:
        try:
            cur = json.loads(row.meta_json or "{}")
        except json.JSONDecodeError:
            cur = {}
        if isinstance(cur, dict):
            cur.update(meta_patch)
            row.meta_json = json.dumps(cur, ensure_ascii=False)
    await db.commit()
    return {
        "session_id": row.session_id,
        "material_id": row.material_id,
        "intent": row.intent,
        "turns": int(row.turns or 0),
    }


async def tutor_memory_excerpt(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
) -> str:
    row = (
        await db.execute(
            select(TutorSessionRow).where(
                TutorSessionRow.session_id == session_id,
                TutorSessionRow.user_id == user_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        return ""
    try:
        meta = json.loads(row.meta_json or "{}")
    except json.JSONDecodeError:
        return ""
    if not isinstance(meta, dict):
        return ""
    return str(meta.get("deeptutor_memory_excerpt") or "").strip()


async def tutor_deeptutor_upstream_id(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
) -> str:
    row = (
        await db.execute(
            select(TutorSessionRow).where(
                TutorSessionRow.session_id == session_id,
                TutorSessionRow.user_id == user_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        return ""
    try:
        meta = json.loads(row.meta_json or "{}")
    except json.JSONDecodeError:
        return ""
    if not isinstance(meta, dict):
        return ""
    return str(meta.get("deeptutor_upstream_session_id") or "").strip()


async def persist_tutor_deeptutor_upstream(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    upstream_session_id: str,
) -> None:
    upstream_session_id = (upstream_session_id or "").strip()
    if not upstream_session_id:
        return
    await touch_tutor_session(
        db,
        user_id=user_id,
        session_id=session_id,
        turns_delta=0,
        meta_patch={"deeptutor_upstream_session_id": upstream_session_id},
    )


async def save_quiz_item(
    db: AsyncSession,
    *,
    user_id: int,
    source_material_id: str,
    item_type: str,
    stem: str,
    answer: str,
    level: str = "",
    payload: dict[str, Any] | None = None,
    item_id: str | None = None,
) -> dict[str, Any]:
    iid = (item_id or "").strip() or uuid.uuid4().hex
    row = QuizItemRow(
        item_id=iid,
        user_id=user_id,
        source_material_id=(source_material_id or "")[:120],
        item_type=(item_type or "mcq")[:32],
        stem=stem or "",
        answer=answer or "",
        level=(level or "")[:16],
        payload_json=json.dumps(payload or {}, ensure_ascii=False),
    )
    db.add(row)
    await db.commit()
    return {"item_id": iid, "source_material_id": source_material_id}


async def today_completion(
    db: AsyncSession,
    user_id: int,
    *,
    day: str | None = None,
) -> dict[str, Any]:
    """Aggregate today's learn events for guided/tutor completion badges."""
    day_key = (day or _utcnow().date().isoformat()).strip()
    rows = (
        await db.execute(
            select(LearnEvent).where(LearnEvent.user_id == user_id)
        )
    ).scalars().all()
    dh_nodes = 0
    dh_sessions = 0
    tutor_starts = 0
    tutor_quizzes = 0
    words_marked = 0
    for row in rows:
        created = row.created_at
        if created is None:
            continue
        if _as_utc(created).date().isoformat() != day_key:
            continue
        et = row.event_type
        if et in ("dh_node_complete", "dh_read_score"):
            dh_nodes += 1
        elif et == "dh_session_complete":
            dh_sessions += 1
        elif et == "tutor_session_start":
            tutor_starts += 1
        elif et == "tutor_ask":
            tutor_starts += 1
        elif et in ("tutor_quiz_generated", "tutor_quiz_answered"):
            tutor_quizzes += 1
        elif et == "tutor_word_marked":
            words_marked += 1
    guided_done = dh_sessions > 0 or dh_nodes >= 2
    tutor_done = tutor_starts > 0 or tutor_quizzes > 0
    return {
        "day": day_key,
        "dh_nodes": dh_nodes,
        "dh_sessions": dh_sessions,
        "tutor_starts": tutor_starts,
        "tutor_quizzes": tutor_quizzes,
        "words_marked": words_marked,
        "guided_done": guided_done,
        "tutor_done": tutor_done,
        "oral_track_done": guided_done or tutor_done,
    }


def goal_catalog() -> list[dict[str, str]]:
    return list(GOAL_CATALOG)
