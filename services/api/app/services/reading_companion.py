"""受控伴读闭环：块级问答 + 双维判定 + 规范句跟读（方案 §3 状态机）。

定位：挂在阅读 / 口语环节内部的**受控伴读**子循环，与自由话题对练
（``tutor_sessions`` / ``oral_coach``）并存。本服务只做状态控制、判定与
记录；发音打分复用既有 ASR 链路，FSRS 回流走 ``learn_loop.ingest_event``。

三层结构：会话级（session）→ 块级（block_state）→ 轮次级（turn）。
后端状态机控制走向与闸门，大模型只在当前状态内产出判定与文案。
"""

from __future__ import annotations

import json
import logging
import os
import re
import uuid
from typing import Any

import httpx
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import ReadingCompanionSession, ReadingCompanionTurn
from app.services import corpus_retrieval, deeptutor, reading_usage, tutor_local_model
from app.services.llm_env import resolve_deepseek

log = logging.getLogger(__name__)

# ---------------- 枚举口径（方案 §3.6） ----------------

MEANING_CORRECT = "correct"
MEANING_PARTIAL = "partial"
MEANING_WRONG = "wrong"
MEANING_STATUSES = frozenset({MEANING_CORRECT, MEANING_PARTIAL, MEANING_WRONG})

FORM_OK = "ok"
FORM_MINOR = "minor_error"
FORM_HEAVY = "heavy_error"
FORM_STATUSES = frozenset({FORM_OK, FORM_MINOR, FORM_HEAVY})

ERROR_TAGS = frozenset(
    {
        "tense",
        "article",
        "preposition",
        "word_order",
        "chunk",
        "grammar",
        "pronunciation",
        "other",
    }
)

BLOCK_PENDING = "pending"
BLOCK_ACTIVE = "active"
BLOCK_PASSED = "passed"
BLOCK_RETEACH = "reteach"
BLOCK_SKIPPED = "skipped"

OUTCOME_PRAISE = "praise"
OUTCOME_MODEL_READBACK = "model_readback"
OUTCOME_HINT_RETRY = "hint_retry"
OUTCOME_RETEACH = "reteach"
OUTCOME_SKIPPED = "skipped"

# ---------------- 闸门阈值（方案 §3.5，可用环境变量覆盖） ----------------


def _int_env(name: str, default: int) -> int:
    try:
        return max(1, int(os.environ.get(name, "").strip()))
    except (TypeError, ValueError):
        return default


MAX_RETRY_PER_TURN = _int_env("COMPANION_MAX_RETRY", 2)
MAX_READBACK_ATTEMPTS = _int_env("COMPANION_MAX_READBACK", 2)
MAX_TURNS_PER_BLOCK = _int_env("COMPANION_MAX_BLOCK_TURNS", 5)
READBACK_PASS_SCORE = _int_env("COMPANION_READBACK_PASS", 80)

# ---------------- 纯函数：归一化与分支决策 ----------------


def normalize_meaning(value: str | None) -> str:
    v = (value or "").strip().lower()
    return v if v in MEANING_STATUSES else MEANING_WRONG


def normalize_form(value: str | None) -> str:
    v = (value or "").strip().lower()
    return v if v in FORM_STATUSES else FORM_OK


def normalize_error_tags(values: list[Any] | None) -> list[str]:
    out: list[str] = []
    for item in values or []:
        tag = str(item or "").strip().lower()
        if tag in ERROR_TAGS and tag not in out:
            out.append(tag)
    return out


def resolve_action(meaning: str, form: str, *, retry_count: int) -> str:
    """反馈分支矩阵（方案 §3.4），返回本轮 outcome。

    - 要点对 + 表达顺：直接表扬
    - 要点对 + 表达有误：给规范句并接跟读
    - 要点部分对 / 错：先给提示重答；重答次数用完再给规范句
    """
    if meaning == MEANING_CORRECT and form == FORM_OK:
        return OUTCOME_PRAISE
    if meaning == MEANING_CORRECT:
        return OUTCOME_MODEL_READBACK
    if retry_count < MAX_RETRY_PER_TURN:
        return OUTCOME_HINT_RETRY
    return OUTCOME_MODEL_READBACK


def _new_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex[:12]}"


def _parse_json_object(text: str | None) -> dict[str, Any] | None:
    if not text:
        return None
    cleaned = text.strip()
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)
    try:
        return json.loads(cleaned)
    except (ValueError, TypeError):
        match = re.search(r"\{.*\}", cleaned, re.DOTALL)
        if match:
            try:
                return json.loads(match.group(0))
            except (ValueError, TypeError):
                return None
    return None


# ---------------- Prompt（方案 §5.2） ----------------

JUDGE_SYSTEM = (
    "你是爱快英语的伴读评判助手。只依据当前阅读块的原文与参考要点，"
    "对孩子的英文作答做两级判定：\n"
    "1. 语义要点 meaning_status：correct（要点答对）/ partial（部分答对）/ wrong（未答对）。\n"
    "2. 表达形式 form_status：ok（表达通顺）/ minor_error（小错，不影响理解）/ "
    "heavy_error（时态、语序、结构等影响理解的错误）。\n"
    "原则：语义优先于形式；要点不对时不要先纠表达；要点对了但表达有误，先保护开口意愿，"
    "再给出规范完整句。锁定同源词池，不引入超纲词。\n"
    "praise 用一两句简单自然的英语回应学生刚说的具体内容。完全正确时结合原文解释原因；"
    "部分正确或错误时只提示回看哪条线索，不提前透露答案，不虚假表扬；表达有误时说明一个改进点。"
    "没有发音评测依据时不要评价发音。focus_words 只给原文相关的英文单词或语块。\n"
    "只输出 JSON，字段：meaning_status, form_status, error_tags（数组，取值 "
    "tense/article/preposition/word_order/chunk/grammar/pronunciation/other），"
    "model_sentence（规范完整英文句，表达正确时可为空），praise（先肯定要点的简短英文反馈），"
    "focus_words（本轮关注的词/语块，数组）。"
)


def build_judge_user_prompt(
    *,
    chunk_text: str,
    reference_points: list[str],
    prompt_text: str,
    spoken_text: str,
    level: str = "",
) -> str:
    points = "\n".join(f"- {p}" for p in reference_points if p) or "- （未提供参考要点，依据原文判断）"
    return (
        f"级别：{level or '未指定'}\n"
        f"阅读块原文：\n{chunk_text[:3000]}\n\n"
        f"参考要点：\n{points}\n\n"
        f"提问：{prompt_text}\n"
        f"孩子作答：{spoken_text}\n\n"
        "请按系统要求输出判定 JSON。"
    )


QUESTION_SYSTEM = (
    "你是爱快英语的伴读出题助手。依据阅读块原文与参考要点，生成一道简短的英文理解题。\n"
    "L1 以事实题为主（who/what/where/why），句子简短，匹配给定级别；锁定同源词池，"
    "不引入超纲词，不输出答案，不输出选项。"
)


def build_question_prompt(
    *,
    chunk_text: str,
    reference_points: list[str] | None = None,
    level: str = "",
    question_level: str = "L1",
) -> str:
    points = "\n".join(f"- {p}" for p in (reference_points or []) if p)
    points_block = f"参考要点：\n{points}\n\n" if points else ""
    return (
        f"级别：{level or '未指定'}；问题难度：{question_level}（L1 事实题为主）。\n"
        f"阅读块原文：\n{chunk_text[:3000]}\n\n"
        f"{points_block}"
        "只输出题目本身（一句英文问句），不要答案。"
    )


def _clean_question(text: str | None) -> str:
    """清洗模型出题结果：优先解析 JSON 的 question 字段，否则去代码块/引号、
    取首句、截断长度。"""
    if not text:
        return ""
    cleaned = text.strip()
    parsed = _parse_json_object(cleaned)
    if isinstance(parsed, dict) and parsed.get("question"):
        cleaned = str(parsed["question"])
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)
    cleaned = cleaned.strip().strip('"').strip("'").strip()
    # 优先截到问号；否则取第一句句号
    m = re.search(r"[^.!?]*\?", cleaned)
    if m:
        cleaned = m.group(0).strip()
    else:
        m2 = re.search(r"[^.!?]*[.!?]", cleaned)
        if m2:
            cleaned = m2.group(0).strip()
    cleaned = cleaned[:200].strip()
    return cleaned


# ---------------- LLM 三级兜底（对齐 basic_lesson 模式） ----------------


async def _judge_via_deeptutor(user_prompt: str) -> dict[str, Any] | None:
    if not deeptutor.is_configured():
        return None
    try:
        result = await deeptutor.ask(
            deeptutor.endpoint(),
            [
                {"role": "system", "content": JUDGE_SYSTEM},
                {"role": "user", "content": user_prompt},
            ],
            capability="chat",
        )
        return _parse_json_object(result.text)
    except deeptutor.DeepTutorUnavailable as exc:
        log.warning("companion judge deeptutor unavailable: %s", exc)
        return None


async def _judge_via_local(user_prompt: str) -> dict[str, Any] | None:
    if not os.environ.get("TUTOR_OLLAMA_BASE_URL"):
        return None
    schema = {
        "type": "object",
        "properties": {
            "meaning_status": {"type": "string"},
            "form_status": {"type": "string"},
            "error_tags": {"type": "array", "items": {"type": "string"}},
            "model_sentence": {"type": "string"},
            "praise": {"type": "string"},
            "focus_words": {"type": "array", "items": {"type": "string"}},
        },
        "required": ["meaning_status", "form_status"],
    }
    content = await tutor_local_model.generate_json(
        JUDGE_SYSTEM, user_prompt, schema=schema
    )
    return _parse_json_object(content)


async def _judge_via_deepseek(user_prompt: str) -> dict[str, Any] | None:
    llm = resolve_deepseek()
    if not llm.get("key"):
        return None
    try:
        async with httpx.AsyncClient(timeout=50.0, trust_env=False) as client:
            resp = await client.post(
                f"{llm['base']}/chat/completions",
                headers={"Authorization": f"Bearer {llm['key']}"},
                json={
                    "model": llm["model"],
                    "temperature": 0.3,
                    "max_tokens": 600,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {"role": "system", "content": JUDGE_SYSTEM},
                        {"role": "user", "content": user_prompt},
                    ],
                },
            )
            resp.raise_for_status()
            payload = resp.json()
            reading_usage.deepseek(payload, llm["model"])
            content = payload["choices"][0]["message"]["content"]
        return _parse_json_object(content)
    except (httpx.HTTPError, KeyError, ValueError, TypeError) as exc:
        log.warning("companion judge deepseek failed: %s", type(exc).__name__)
        return None


async def judge_answer(
    *,
    chunk_text: str,
    reference_points: list[str],
    prompt_text: str,
    spoken_text: str,
    level: str = "",
) -> dict[str, Any] | None:
    """三级兜底产出判定；任一通道失败顺延，全部失败返回 None（服务走降级）。"""
    user_prompt = build_judge_user_prompt(
        chunk_text=chunk_text,
        reference_points=reference_points,
        prompt_text=prompt_text,
        spoken_text=spoken_text,
        level=level,
    )
    for judge in (_judge_via_deeptutor, _judge_via_local, _judge_via_deepseek):
        payload = await judge(user_prompt)
        if payload and payload.get("meaning_status"):
            return payload
    return None


# ---------------- 出题三级兜底（T1） ----------------


async def _question_via_deeptutor(user_prompt: str) -> str | None:
    if not deeptutor.is_configured():
        return None
    try:
        result = await deeptutor.ask(
            deeptutor.endpoint(),
            [
                {"role": "system", "content": QUESTION_SYSTEM},
                {"role": "user", "content": user_prompt},
            ],
            capability="chat",
        )
        return _clean_question(result.text) or None
    except deeptutor.DeepTutorUnavailable as exc:
        log.warning("companion question deeptutor unavailable: %s", exc)
        return None


async def _question_via_local(user_prompt: str) -> str | None:
    if not os.environ.get("TUTOR_OLLAMA_BASE_URL"):
        return None
    schema = {
        "type": "object",
        "properties": {"question": {"type": "string"}},
        "required": ["question"],
    }
    content = await tutor_local_model.generate_json(
        QUESTION_SYSTEM, user_prompt, schema=schema
    )
    parsed = _parse_json_object(content)
    return _clean_question(str((parsed or {}).get("question") or "")) or None


async def _question_via_deepseek(user_prompt: str) -> str | None:
    llm = resolve_deepseek()
    if not llm.get("key"):
        return None
    try:
        async with httpx.AsyncClient(timeout=40.0, trust_env=False) as client:
            resp = await client.post(
                f"{llm['base']}/chat/completions",
                headers={"Authorization": f"Bearer {llm['key']}"},
                json={
                    "model": llm["model"],
                    "temperature": 0.3,
                    "max_tokens": 120,
                    "response_format": {"type": "json_object"},
                    "messages": [
                        {
                            "role": "system",
                            "content": QUESTION_SYSTEM
                            + '\n只输出 JSON：{"question": "..."}。',
                        },
                        {"role": "user", "content": user_prompt},
                    ],
                },
            )
            resp.raise_for_status()
            payload = resp.json()
            reading_usage.deepseek(payload, llm["model"])
            content = payload["choices"][0]["message"]["content"]
        parsed = _parse_json_object(content)
        if parsed and parsed.get("question"):
            return _clean_question(str(parsed["question"])) or None
        return _clean_question(content) or None
    except (httpx.HTTPError, KeyError, ValueError, TypeError) as exc:
        log.warning("companion question deepseek failed: %s", type(exc).__name__)
        return None


# ---------------- 仓储 ----------------


async def _get_session(db: AsyncSession, session_id: str) -> ReadingCompanionSession | None:
    return (
        await db.execute(
            select(ReadingCompanionSession).where(
                ReadingCompanionSession.session_id == session_id
            )
        )
    ).scalar_one_or_none()


async def start_session(
    db: AsyncSession,
    *,
    user_id: int,
    material_type: str,
    material_id: str,
    current_chunk: str = "",
    meta: dict[str, Any] | None = None,
) -> ReadingCompanionSession:
    """同一用户 + 素材复用既有会话；不存在则创建。"""
    existing = (
        await db.execute(
            select(ReadingCompanionSession).where(
                ReadingCompanionSession.user_id == user_id,
                ReadingCompanionSession.material_type == material_type,
                ReadingCompanionSession.material_id == material_id,
            )
        )
    ).scalar_one_or_none()
    if existing is not None:
        if current_chunk:
            existing.current_chunk = current_chunk
        return existing

    row = ReadingCompanionSession(
        session_id=_new_id("cmp"),
        user_id=user_id,
        material_type=material_type or "reading",
        material_id=material_id,
        current_chunk=current_chunk,
        block_state=BLOCK_PENDING,
        meta_json=json.dumps(meta or {}, ensure_ascii=False),
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return row


async def get_state(db: AsyncSession, *, user_id: int, session_id: str) -> dict[str, Any] | None:
    session = await _get_session(db, session_id)
    if session is None or session.user_id != user_id:
        return None
    turns = (
        await db.execute(
            select(ReadingCompanionTurn)
            .where(ReadingCompanionTurn.session_id == session_id)
            .order_by(ReadingCompanionTurn.turn_no)
        )
    ).scalars().all()
    return {
        "session_id": session.session_id,
        "material_type": session.material_type,
        "material_id": session.material_id,
        "current_chunk": session.current_chunk,
        "block_state": session.block_state,
        "passed_count": session.passed_count,
        "reteach_count": session.reteach_count,
        "total_turns": session.total_turns,
        "turns": [_turn_dict(t) for t in turns],
        "meta": json.loads(session.meta_json or "{}"),
    }


def _turn_dict(turn: ReadingCompanionTurn) -> dict[str, Any]:
    return {
        "turn_id": turn.turn_id,
        "chunk_ref": turn.chunk_ref,
        "turn_no": turn.turn_no,
        "prompt_text": turn.prompt_text,
        "spoken_text": turn.spoken_text,
        "meaning_status": turn.meaning_status,
        "form_status": turn.form_status,
        "error_tags": turn.error_tags or [],
        "model_sentence": turn.model_sentence,
        "hint_used": turn.hint_used or [],
        "readback_score": turn.readback_score,
        "readback_attempts": turn.readback_attempts,
        "outcome": turn.outcome,
    }


# ---------------- 轮次动作 ----------------


def _corpus_pack(
    session: ReadingCompanionSession,
    *,
    bind_object: str,
    scene: str,
    atoms: list[str] | None,
    excerpt: str,
    level: str,
) -> dict[str, Any]:
    """按会话素材上下文取统一语料包（未命中 matched=False，由本流程降级）。"""
    return corpus_retrieval.retrieve({
        'material_type': session.material_type,
        'material_id': session.material_id,
        'bind_object': bind_object,
        'scene': scene,
        'atoms': atoms or [],
        'excerpt': excerpt,
        'level': level,
        'source_ref': {'kind': session.material_type, 'pointer': session.material_id},
    })


def _compact_corpus(pack: dict[str, Any]) -> dict[str, Any]:
    return corpus_retrieval.compact_pack(pack)


async def prepare_question(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    chunk_text: str,
    chunk_ref: str = "",
    reference_points: list[str] | None = None,
    level: str = "",
    question_level: str = "L1",
    bind_object: str = "",
    scene: str = "",
    atoms: list[str] | None = None,
) -> dict[str, Any]:
    """T1 出题：依据当前块生成一道理解题。通道全失败降级为不可用，不阻断阅读。"""
    session = await _get_session(db, session_id)
    if session is None or session.user_id != user_id:
        raise KeyError("companion session not found")

    corpus_pack = _corpus_pack(
        session,
        bind_object=bind_object,
        scene=scene,
        atoms=atoms,
        excerpt=chunk_text,
        level=level,
    )

    # 语料包只作讲解联想返回前端，不并入出题参考要点；出题依据仍为原文与既有要点。
    user_prompt = build_question_prompt(
        chunk_text=chunk_text,
        reference_points=reference_points,
        level=level,
        question_level=question_level,
    )
    for generator in (
        _question_via_deeptutor,
        _question_via_local,
        _question_via_deepseek,
    ):
        async with reading_usage.collect(session_id):
            question = await generator(user_prompt)
        if question:
            return {
                "ok": True,
                "question": question,
                "chunk_ref": chunk_ref,
                "question_level": question_level,
                "corpus": _compact_corpus(corpus_pack),
            }
    return {
        "ok": False,
        "reason": "question_unavailable",
        "question": "",
        "chunk_ref": chunk_ref,
        "corpus": _compact_corpus(corpus_pack),
    }


async def submit_answer(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    prompt_text: str,
    spoken_text: str,
    chunk_ref: str = "",
    chunk_text: str = "",
    reference_points: list[str] | None = None,
    level: str = "",
    bind_object: str = "",
    scene: str = "",
    atoms: list[str] | None = None,
) -> dict[str, Any]:
    """提交一轮作答：双维判定 → 分支决策 → 落库。

    返回判定结果与下一步动作（是否需要跟读 / 是否给提示重答）。
    """
    session = await _get_session(db, session_id)
    if session is None or session.user_id != user_id:
        raise KeyError("companion session not found")

    if session.total_turns >= MAX_TURNS_PER_BLOCK:
        session.block_state = BLOCK_SKIPPED
        await db.commit()
        return {
            "ok": False,
            "reason": "block_turns_exhausted",
            "block_state": BLOCK_SKIPPED,
        }

    corpus_pack = _corpus_pack(
        session,
        bind_object=bind_object,
        scene=scene,
        atoms=atoms,
        excerpt=chunk_text,
        level=level,
    )

    # 评判依据为原文与既有参考要点；语料包不参与判定，仅随结果返回讲解。
    async with reading_usage.collect(session_id):
        judge = await judge_answer(
            chunk_text=chunk_text,
            reference_points=reference_points or [],
            prompt_text=prompt_text,
            spoken_text=spoken_text,
            level=level,
        )

    turn_no = session.total_turns + 1
    # 同一题重答：统计该题已有轮次作为 retry_count（按 chunk_ref + prompt 归组）
    prior = (
        await db.execute(
            select(ReadingCompanionTurn).where(
                ReadingCompanionTurn.session_id == session_id,
                ReadingCompanionTurn.chunk_ref == chunk_ref,
                ReadingCompanionTurn.prompt_text == prompt_text,
            )
        )
    ).scalars().all()
    retry_count = len(prior)

    if judge is None:
        # 判定通道全失败：降级为不阻断，给规范句留空，标记 skipped 供后续人工/重试
        turn = ReadingCompanionTurn(
            turn_id=_new_id("cmpt"),
            session_id=session_id,
            user_id=user_id,
            chunk_ref=chunk_ref,
            turn_no=turn_no,
            prompt_text=prompt_text,
            spoken_text=spoken_text,
            meaning_status=MEANING_WRONG,
            form_status=FORM_OK,
            error_tags=[],
            model_sentence="",
            hint_used=[],
            outcome=OUTCOME_SKIPPED,
        )
        db.add(turn)
        session.total_turns = turn_no
        session.block_state = BLOCK_RETEACH
        await db.commit()
        return {
            "ok": False,
            "reason": "judge_unavailable",
            "turn": _turn_dict(turn),
            "block_state": session.block_state,
            "corpus": _compact_corpus(corpus_pack),
        }

    meaning = normalize_meaning(judge.get("meaning_status"))
    form = normalize_form(judge.get("form_status"))
    error_tags = normalize_error_tags(judge.get("error_tags"))
    model_sentence = str(judge.get("model_sentence") or "").strip()
    praise = str(judge.get("praise") or "").strip()
    focus_words = [str(w).strip() for w in (judge.get("focus_words") or []) if str(w).strip()][:12]

    outcome = resolve_action(meaning, form, retry_count=retry_count)
    if outcome == OUTCOME_MODEL_READBACK and not model_sentence:
        # 需要跟读却没有规范句：退回提示重答，避免空跟读
        outcome = OUTCOME_HINT_RETRY if retry_count < MAX_RETRY_PER_TURN else OUTCOME_PRAISE

    hint_used: list[str] = []
    if outcome == OUTCOME_HINT_RETRY:
        hint_used = focus_words or ["chunk"]

    turn = ReadingCompanionTurn(
        turn_id=_new_id("cmpt"),
        session_id=session_id,
        user_id=user_id,
        chunk_ref=chunk_ref,
        turn_no=turn_no,
        prompt_text=prompt_text,
        spoken_text=spoken_text,
        meaning_status=meaning,
        form_status=form,
        error_tags=error_tags,
        model_sentence=model_sentence,
        hint_used=hint_used,
        outcome=outcome,
    )
    db.add(turn)
    session.total_turns = turn_no
    if session.block_state == BLOCK_PENDING:
        session.block_state = BLOCK_ACTIVE
    await db.commit()
    await db.refresh(turn)

    return {
        "ok": True,
        "outcome": outcome,
        "meaning_status": meaning,
        "form_status": form,
        "error_tags": error_tags,
        "praise": praise,
        "model_sentence": model_sentence,
        "focus_words": focus_words,
        "need_readback": outcome == OUTCOME_MODEL_READBACK,
        "need_retry": outcome == OUTCOME_HINT_RETRY,
        "turn": _turn_dict(turn),
        "block_state": session.block_state,
        "corpus": _compact_corpus(corpus_pack),
    }


async def submit_readback(
    db: AsyncSession,
    *,
    user_id: int,
    turn_id: str,
    score: int,
) -> dict[str, Any]:
    """提交规范句跟读得分；达标即收口，超限记巩固。

    打分来自既有 ASR 链路，本服务只判定达标与计数。
    """
    turn = (
        await db.execute(
            select(ReadingCompanionTurn).where(ReadingCompanionTurn.turn_id == turn_id)
        )
    ).scalar_one_or_none()
    if turn is None or turn.user_id != user_id:
        raise KeyError("companion turn not found")

    turn.readback_attempts = (turn.readback_attempts or 0) + 1
    turn.readback_score = int(max(0, min(100, score)))
    passed = turn.readback_score >= READBACK_PASS_SCORE

    if passed:
        turn.outcome = OUTCOME_MODEL_READBACK
    elif turn.readback_attempts >= MAX_READBACK_ATTEMPTS:
        turn.outcome = OUTCOME_RETEACH
    # 未达标且次数未用完：保持待跟读状态，由前端再次提交

    await db.commit()
    session = await _get_session(db, turn.session_id)
    if session is not None:
        if passed:
            session.block_state = BLOCK_PASSED
            session.passed_count = session.passed_count + 1
        elif turn.outcome == OUTCOME_RETEACH:
            session.block_state = BLOCK_RETEACH
            session.reteach_count = session.reteach_count + 1
        await db.commit()

    return {
        "ok": True,
        "turn_id": turn.turn_id,
        "readback_score": turn.readback_score,
        "readback_attempts": turn.readback_attempts,
        "passed": passed,
        "outcome": turn.outcome,
    }


async def finish_block(
    db: AsyncSession,
    *,
    user_id: int,
    session_id: str,
    next_chunk: str = "",
) -> dict[str, Any]:
    """块收口：依据本块轮次结果定 passed / reteach，推进到下一块。"""
    session = await _get_session(db, session_id)
    if session is None or session.user_id != user_id:
        raise KeyError("companion session not found")

    block_turns = (
        await db.execute(
            select(ReadingCompanionTurn).where(
                ReadingCompanionTurn.session_id == session_id,
                ReadingCompanionTurn.chunk_ref == session.current_chunk,
            )
        )
    ).scalars().all()
    has_reteach = any(t.outcome == OUTCOME_RETEACH for t in block_turns)
    if has_reteach:
        session.block_state = BLOCK_RETEACH
        session.reteach_count = session.reteach_count + 1
    else:
        session.block_state = BLOCK_PASSED
        session.passed_count = session.passed_count + 1
    if next_chunk:
        session.current_chunk = next_chunk
        session.block_state = BLOCK_PENDING
    await db.commit()
    return {
        "session_id": session.session_id,
        "block_state": session.block_state,
        "passed_count": session.passed_count,
        "reteach_count": session.reteach_count,
        "next_chunk": session.current_chunk,
    }
