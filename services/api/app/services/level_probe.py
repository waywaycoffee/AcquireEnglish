"""Six-dimension level probe (DeepTutor interviewer) → user_levels via level_probe events."""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.services import deeptutor, learn_loop as loop

_RUBRIC_PATH = (
    Path(__file__).resolve().parent.parent.parent / "data" / "level_rubric_v1.json"
)
_JSON_FENCE = re.compile(r"```(?:json)?\s*([\s\S]*?)```", re.IGNORECASE)
_PROBE_INTENT = "level_probe"


class LevelProbeError(ValueError):
    pass


@lru_cache(maxsize=1)
def load_rubric() -> dict[str, Any]:
    raw = _RUBRIC_PATH.read_text(encoding="utf-8")
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise LevelProbeError("invalid rubric")
    return data


def parse_probe_turn_payload(text: str) -> dict[str, Any]:
    """Normalize DeepTutor / LLM strict-JSON turn body."""
    raw = (text or "").strip()
    if not raw:
        return {}
    fenced = _JSON_FENCE.search(raw)
    if fenced:
        raw = fenced.group(1).strip()
    try:
        obj = json.loads(raw)
    except json.JSONDecodeError:
        return {
            "question": raw[:2000],
            "dimension": "reading",
            "feedback": "",
            "turn_index": 1,
            "done": False,
            "raw": True,
        }
    if not isinstance(obj, dict):
        return {}
    dim = str(obj.get("dimension") or "reading").strip().lower()
    if dim not in loop.LEVEL_DIMENSIONS:
        dim = "reading"
    question = str(
        obj.get("question") or obj.get("stem") or obj.get("prompt") or ""
    ).strip()
    if not question:
        question = raw[:2000]
    partial = obj.get("partial_scores") or obj.get("scores") or {}
    if not isinstance(partial, dict):
        partial = {}
    cleaned_partial: dict[str, float] = {}
    for key, val in partial.items():
        dk = str(key).strip().lower()
        if dk not in loop.LEVEL_DIMENSIONS:
            continue
        try:
            cleaned_partial[dk] = max(0.0, min(100.0, float(val)))
        except (TypeError, ValueError):
            continue
    return {
        "question": question[:4000],
        "dimension": dim,
        "feedback": str(obj.get("feedback") or "").strip()[:2000],
        "turn_index": int(obj.get("turn_index") or 1),
        "done": bool(obj.get("done")),
        "speaking_shadow_sentence": str(
            obj.get("speaking_shadow_sentence")
            or obj.get("shadow_sentence")
            or ""
        ).strip()[:500],
        "partial_scores": cleaned_partial,
        "raw": bool(obj.get("raw")),
    }


def parse_finish_scores_payload(text: str) -> list[dict[str, Any]]:
    raw = (text or "").strip()
    if not raw:
        return []
    fenced = _JSON_FENCE.search(raw)
    if fenced:
        raw = fenced.group(1).strip()
    try:
        obj = json.loads(raw)
    except json.JSONDecodeError:
        return []
    if isinstance(obj, list):
        bucket = obj
    elif isinstance(obj, dict):
        bucket = obj.get("observed_scores") or obj.get("scores") or obj.get("dimensions")
        if not isinstance(bucket, list):
            bucket = []
    else:
        return []
    out: list[dict[str, Any]] = []
    seen: set[str] = set()
    for row in bucket:
        if not isinstance(row, dict):
            continue
        dim = str(row.get("dimension") or "").strip().lower()
        if dim not in loop.LEVEL_DIMENSIONS or dim in seen:
            continue
        try:
            score = float(row.get("score"))
        except (TypeError, ValueError):
            continue
        score = max(0.0, min(100.0, score))
        conf_raw = row.get("confidence")
        confidence: float | None = None
        if conf_raw is not None:
            try:
                confidence = max(0.0, min(1.0, float(conf_raw)))
            except (TypeError, ValueError):
                confidence = None
        seen.add(dim)
        out.append(
            {
                "dimension": dim,
                "score": score,
                "confidence": confidence,
                "rationale": str(row.get("rationale") or "").strip()[:500],
                "evidence": str(row.get("evidence") or "probe").strip()[:64],
            }
        )
    return out


def validate_observed_scores(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    rubric = load_rubric()
    min_dims = int((rubric.get("session") or {}).get("min_dimensions_covered") or 4)
    if len(rows) < min_dims:
        raise LevelProbeError(f"observed_scores need at least {min_dims} dimensions")
    return rows


def _probe_system_prompt(
    *,
    levels: dict[str, Any],
    goal_code: str,
    turn_index: int,
    max_turns: int,
) -> str:
    rubric = load_rubric()
    dim_lines = []
    for item in levels.get("dimensions") or []:
        if not isinstance(item, dict):
            continue
        dim = str(item.get("dimension") or "")
        if dim not in loop.LEVEL_DIMENSIONS:
            continue
        dim_meta = (rubric.get("dimension_rubric") or {}).get(dim) or {}
        hints = dim_meta.get("probe_hints") or []
        hint = "；".join(str(h) for h in hints[:2])
        dim_lines.append(
            f"- {dim}: score={item.get('score')} conf={item.get('confidence')} "
            f"样本={item.get('sample_count')}; 探针: {hint}"
        )
    schema = json.dumps(
        rubric.get("turn_output_schema") or {},
        ensure_ascii=False,
        indent=0,
    )
    goal = goal_code or "未设定"
    playbook = ""
    try:
        from shared.aikua_playbook import module_policy_block
    except ImportError:  # pragma: no cover
        try:
            from aikua_playbook import module_policy_block  # type: ignore
        except ImportError:
            module_policy_block = None  # type: ignore
    if module_policy_block is not None:
        playbook = module_policy_block("level_probe")
    playbook_bit = f"\n{playbook}" if playbook else ""
    return (
        "你是爱快英语「六维水平探针」面试官。根据 rubric 出题、评判，更新 soft 观察分。"
        "仅用 JSON 回复（无 Markdown 围栏外文字）。"
        f"\n考试目标 goal_code={goal}。"
        f"\n当前服务器侧六维估计（0-100）:\n" + "\n".join(dim_lines)
        + f"\n本轮 turn_index={turn_index}，最多 {max_turns} 轮。"
        "优先覆盖 confidence 低或未覆盖的维度；口语维可给 speaking_shadow_sentence。"
        "监听/写作勿跳过。"
        "每次只问一道题，不要提前展示答案；根据回答动态调整难度。"
        f"{playbook_bit}"
        f"\n输出 JSON 必须符合 schema:\n{schema}"
    )


def _build_turn_user_content(
    *,
    answer: str,
    history: list[dict[str, str]],
    turn_index: int,
) -> str:
    lines = [
        f"学习者作答（第 {turn_index} 轮）: {(answer or '（首题，无作答）')[:3000]}",
        "请给出下一题 JSON；若已覆盖足够维度且信息充分可设 done=true。",
    ]
    if history:
        tail = history[-6:]
        recap = json.dumps(tail, ensure_ascii=False)
        lines.insert(0, f"对话摘要: {recap[:3500]}")
    return "\n".join(lines)


async def _load_probe_session(
    db: AsyncSession, *, user_id: int, session_id: str
) -> dict[str, Any]:
    from app.models import TutorSessionRow

    row = (
        await db.execute(
            select(TutorSessionRow).where(
                TutorSessionRow.session_id == session_id,
                TutorSessionRow.user_id == user_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        raise KeyError("probe_session")
    if (row.intent or "") != _PROBE_INTENT:
        raise KeyError("probe_session")
    try:
        meta = json.loads(row.meta_json or "{}")
    except json.JSONDecodeError:
        meta = {}
    if not isinstance(meta, dict):
        meta = {}
    return {
        "row": row,
        "session_id": row.session_id,
        "meta": meta,
        "turns": int(row.turns or 0),
    }


async def start_probe(
    db: AsyncSession,
    *,
    user_id: int,
    goal_code: str = "",
    deeptutor_required: bool = True,
) -> dict[str, Any]:
    if deeptutor_required and not deeptutor.is_configured():
        raise deeptutor.DeepTutorNotConfigured()
    rubric = load_rubric()
    levels = await loop.get_levels(db, user_id=user_id)
    if not goal_code:
        goal_code = str(levels.get("goal_code") or "")
    max_turns = int((rubric.get("session") or {}).get("max_turns") or 6)
    meta = {
        "probe": True,
        "rubric_version": rubric.get("version") or "level_rubric_v1",
        "goal_code": goal_code,
        "max_turns": max_turns,
        "turn_index": 0,
        "history": [],
        "partial_scores": {},
        "levels_snapshot": levels,
    }
    started = await loop.start_tutor_session(
        db,
        user_id=user_id,
        material_id="level_probe",
        intent=_PROBE_INTENT,
        meta=meta,
    )
    return {
        "session_id": started["session_id"],
        "rubric_version": meta["rubric_version"],
        "max_turns": max_turns,
        "goal_code": goal_code,
        "levels": {
            "dimensions": levels.get("dimensions") or [],
            "viz_allowed": levels.get("viz_allowed"),
        },
        "deeptutor_configured": deeptutor.is_configured(),
    }


async def probe_turn(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    answer: str = "",
    deeptutor_url: str,
) -> dict[str, Any]:
    sess = await _load_probe_session(db, user_id=user_id, session_id=session_id)
    meta = sess["meta"]
    rubric = load_rubric()
    max_turns = int(meta.get("max_turns") or (rubric.get("session") or {}).get("max_turns") or 6)
    turn_index = int(meta.get("turn_index") or 0) + 1
    if turn_index > max_turns:
        raise LevelProbeError("probe_session_complete")

    levels = meta.get("levels_snapshot") or await loop.get_levels(db, user_id=user_id)
    goal_code = str(meta.get("goal_code") or levels.get("goal_code") or "")
    history: list[dict[str, str]] = list(meta.get("history") or [])

    system = _probe_system_prompt(
        levels=levels,
        goal_code=goal_code,
        turn_index=turn_index,
        max_turns=max_turns,
    )
    user_content = _build_turn_user_content(
        answer=answer.strip(),
        history=history,
        turn_index=turn_index,
    )
    prompt = f"[system]\n{system}\n\n[user]\n{user_content}"

    upstream = await loop.tutor_deeptutor_upstream_id(
        db, user_id=user_id, session_id=session_id
    )
    memory_excerpt = await loop.resolve_tutor_memory_excerpt(
        db, user_id=user_id, session_id=session_id
    )
    turn = await deeptutor.ask_questions_turn(
        deeptutor_url,
        prompt=prompt,
        upstream_session_id=upstream or None,
        reading_material_id="level_probe",
        memory_excerpt=memory_excerpt or None,
    )
    if turn.upstream_session_id:
        await loop.persist_tutor_deeptutor_upstream(
            db,
            user_id=user_id,
            session_id=session_id,
            upstream_session_id=turn.upstream_session_id,
        )

    parsed = parse_probe_turn_payload(turn.text)
    question = parsed.get("question") or turn.text[:2000]
    feedback = parsed.get("feedback") or ""
    dimension = parsed.get("dimension") or "reading"
    partial: dict[str, float] = dict(meta.get("partial_scores") or {})
    for k, v in (parsed.get("partial_scores") or {}).items():
        partial[k] = v

    if answer.strip():
        history.append({"role": "user", "content": answer.strip()[:2000]})
    history.append(
        {
            "role": "assistant",
            "content": json.dumps(
                {
                    "question": question,
                    "dimension": dimension,
                    "feedback": feedback,
                },
                ensure_ascii=False,
            )[:3000],
        }
    )

    done = bool(parsed.get("done")) or turn_index >= max_turns
    meta_patch = {
        "turn_index": turn_index,
        "history": history[-16:],
        "partial_scores": partial,
        "last_dimension": dimension,
        "last_question": question,
        "speaking_shadow_sentence": parsed.get("speaking_shadow_sentence") or "",
        "probe_done": done,
    }
    await loop.touch_tutor_session(
        db,
        user_id=user_id,
        session_id=session_id,
        turns_delta=1,
        meta_patch=meta_patch,
    )

    return {
        "session_id": session_id,
        "turn_index": turn_index,
        "max_turns": max_turns,
        "question": question,
        "feedback": feedback,
        "dimension": dimension,
        "done": done,
        "speaking_shadow_sentence": meta_patch.get("speaking_shadow_sentence") or "",
        "partial_scores": partial,
        "source": "deeptutor",
    }


async def finish_probe(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    observed_scores: list[dict[str, Any]] | None = None,
    finish_summary: str = "",
) -> dict[str, Any]:
    sess = await _load_probe_session(db, user_id=user_id, session_id=session_id)
    meta = sess["meta"]
    rows: list[dict[str, Any]] = []

    if observed_scores:
        for row in observed_scores:
            if not isinstance(row, dict):
                continue
            dim = str(row.get("dimension") or "").strip().lower()
            if dim not in loop.LEVEL_DIMENSIONS:
                continue
            try:
                score = float(row.get("score"))
            except (TypeError, ValueError):
                continue
            rows.append(
                {
                    "dimension": dim,
                    "score": max(0.0, min(100.0, score)),
                    "confidence": row.get("confidence"),
                    "rationale": row.get("rationale") or "",
                    "evidence": row.get("evidence") or "client",
                }
            )

    if not rows and finish_summary.strip():
        rows = parse_finish_scores_payload(finish_summary)

    if not rows:
        partial: dict[str, float] = dict(meta.get("partial_scores") or {})
        for dim in loop.LEVEL_DIMENSIONS:
            if dim in partial:
                rows.append(
                    {
                        "dimension": dim,
                        "score": partial[dim],
                        "confidence": 0.55,
                        "rationale": "partial_scores",
                        "evidence": "probe_turn",
                    }
                )

    rows = validate_observed_scores(rows)

    ingested: list[dict[str, Any]] = []
    for row in rows:
        dim = row["dimension"]
        payload: dict[str, Any] = {
            "dimension": dim,
            "score": row["score"],
            "session_id": session_id,
            "rubric_version": meta.get("rubric_version"),
            "evidence": row.get("evidence") or "probe",
            "probe_weight": 1.25,
        }
        if row.get("rationale"):
            payload["rationale"] = row["rationale"]
        ev = await loop.ingest_event(
            db,
            user_id=user_id,
            module="probe",
            event_type="level_probe",
            payload=payload,
            event_id=f"level_probe_{session_id}_{dim}",
        )
        ingested.append(ev)

    await loop.touch_tutor_session(
        db,
        user_id=user_id,
        session_id=session_id,
        turns_delta=0,
        meta_patch={"probe_finished": True, "observed_scores": rows},
    )

    levels = await loop.get_levels(db, user_id=user_id)
    return {
        "session_id": session_id,
        "ingested": ingested,
        "observed_scores": rows,
        "profile_hint": "已更新选材画像，掌握路径与导师会按最新六维内分选材（不展示雷达）。",
        "levels": {
            "dimensions": levels.get("dimensions") or [],
            "viz_allowed": levels.get("viz_allowed"),
        },
    }