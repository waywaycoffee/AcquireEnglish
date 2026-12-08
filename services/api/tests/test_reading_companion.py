"""伴读状态机 P0 测试：分支矩阵 + 闸门 + 服务层闭环（不连真实 LLM）。"""

from __future__ import annotations

import os
import tempfile
import uuid
from pathlib import Path

_TEST_DB = (
    Path(tempfile.gettempdir())
    / f"test_companion_{os.getpid()}_{uuid.uuid4().hex}.db"
)
os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{_TEST_DB.as_posix()}"

import pytest  # noqa: E402
import app.models  # noqa: F401
from app.database import Base, engine, SessionLocal  # noqa: E402
from app.services import reading_companion as rc  # noqa: E402


def teardown_module(_module) -> None:  # noqa: D401
    for suffix in ("", "-wal", "-shm", "-journal"):
        Path(str(_TEST_DB) + suffix).unlink(missing_ok=True)


# ---------------- 纯函数：归一化 ----------------


def test_normalize_meaning_unknown_defaults_wrong():
    assert rc.normalize_meaning("correct") == "correct"
    assert rc.normalize_meaning("PARTIAL") == "partial"
    assert rc.normalize_meaning(None) == "wrong"
    assert rc.normalize_meaning("maybe") == "wrong"


def test_normalize_form_unknown_defaults_ok():
    assert rc.normalize_form("minor_error") == "minor_error"
    assert rc.normalize_form("heavy_error") == "heavy_error"
    assert rc.normalize_form("nope") == "ok"


def test_normalize_error_tags_whitelist_and_dedup():
    tags = ["Tense", "tense", "article", "unknown_tag", 3]
    assert rc.normalize_error_tags(tags) == ["tense", "article"]


def test_parse_json_object_strips_fence():
    assert rc._parse_json_object('```json\n{"a": 1}\n```') == {"a": 1}
    assert rc._parse_json_object("no json") is None
    assert rc._parse_json_object(None) is None


# ---------------- 纯函数：反馈分支矩阵（方案 §3.4） ----------------


def test_action_praise_when_correct_and_ok():
    assert rc.resolve_action("correct", "ok", retry_count=0) == rc.OUTCOME_PRAISE


def test_action_model_readback_when_correct_but_form_wrong():
    assert (
        rc.resolve_action("correct", "minor_error", retry_count=0)
        == rc.OUTCOME_MODEL_READBACK
    )
    assert (
        rc.resolve_action("correct", "heavy_error", retry_count=1)
        == rc.OUTCOME_MODEL_READBACK
    )


def test_action_hint_retry_then_model_readback_for_wrong_meaning():
    assert (
        rc.resolve_action("wrong", "ok", retry_count=0) == rc.OUTCOME_HINT_RETRY
    )
    assert (
        rc.resolve_action("partial", "heavy_error", retry_count=1)
        == rc.OUTCOME_HINT_RETRY
    )
    # 重答次数用完 → 给规范句
    assert (
        rc.resolve_action("wrong", "ok", retry_count=rc.MAX_RETRY_PER_TURN)
        == rc.OUTCOME_MODEL_READBACK
    )


# ---------------- 服务层闭环（临时 sqlite，注入假判定） ----------------


@pytest.fixture(autouse=True)
async def _create_tables():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    yield


async def _start_session() -> str:
    async with SessionLocal() as db:
        row = await rc.start_session(
            db,
            user_id=1,
            material_type="reading",
            material_id="art_demo",
            current_chunk="c1",
        )
        return row.session_id


async def test_session_reuse_same_material():
    async with SessionLocal() as db:
        first = await rc.start_session(
            db, user_id=1, material_type="reading", material_id="art_demo"
        )
        second = await rc.start_session(
            db, user_id=1, material_type="reading", material_id="art_demo"
        )
        assert first.session_id == second.session_id


async def test_turn_praise_branch(monkeypatch: pytest.MonkeyPatch):
    async def fake_judge(**_kwargs):
        return {
            "meaning_status": "correct",
            "form_status": "ok",
            "error_tags": [],
            "model_sentence": "",
            "praise": "You got it!",
            "focus_words": [],
        }

    monkeypatch.setattr(rc, "judge_answer", fake_judge)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.submit_answer(
            db,
            user_id=1,
            session_id=session_id,
            prompt_text="Why did the brother go to jail?",
            spoken_text="He picked an apple.",
            chunk_ref="c1",
            chunk_text="The five brothers lived with their father.",
        )
    assert result["ok"] is True
    assert result["outcome"] == rc.OUTCOME_PRAISE
    assert result["need_readback"] is False
    assert result["meaning_status"] == "correct"


async def test_turn_model_readback_then_readback_pass(monkeypatch: pytest.MonkeyPatch):
    async def fake_judge(**_kwargs):
        return {
            "meaning_status": "correct",
            "form_status": "minor_error",
            "error_tags": ["tense"],
            "model_sentence": "He picked an apple from the garden.",
            "praise": "You got the main reason right.",
            "focus_words": ["pick an apple"],
        }

    monkeypatch.setattr(rc, "judge_answer", fake_judge)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.submit_answer(
            db,
            user_id=1,
            session_id=session_id,
            prompt_text="Why?",
            spoken_text="He pick an apple.",
            chunk_ref="c1",
        )
    assert result["outcome"] == rc.OUTCOME_MODEL_READBACK
    assert result["need_readback"] is True
    turn_id = result["turn"]["turn_id"]

    async with SessionLocal() as db:
        rb = await rc.submit_readback(db, user_id=1, turn_id=turn_id, score=86)
    assert rb["passed"] is True
    assert rb["readback_attempts"] == 1


async def test_readback_reteach_after_max_attempts(monkeypatch: pytest.MonkeyPatch):
    async def fake_judge(**_kwargs):
        return {
            "meaning_status": "correct",
            "form_status": "heavy_error",
            "error_tags": ["word_order"],
            "model_sentence": "She opened the red box.",
            "praise": "Good try.",
            "focus_words": [],
        }

    monkeypatch.setattr(rc, "judge_answer", fake_judge)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.submit_answer(
            db,
            user_id=1,
            session_id=session_id,
            prompt_text="What did she open?",
            spoken_text="Open she box red.",
            chunk_ref="c2",
        )
    turn_id = result["turn"]["turn_id"]

    async with SessionLocal() as db:
        low = await rc.submit_readback(db, user_id=1, turn_id=turn_id, score=55)
        assert low["passed"] is False
        again = await rc.submit_readback(
            db, user_id=1, turn_id=turn_id, score=60
        )
    assert again["passed"] is False
    assert again["outcome"] == rc.OUTCOME_RETEACH
    assert again["readback_attempts"] == rc.MAX_READBACK_ATTEMPTS


async def test_block_finish_marks_passed():
    session_id = await _start_session()
    async with SessionLocal() as db:
        result = await rc.finish_block(
            db, user_id=1, session_id=session_id
        )
    assert result["block_state"] == rc.BLOCK_PASSED
    assert result["next_chunk"] == ""


async def test_block_finish_advances_to_next_chunk():
    session_id = await _start_session()
    async with SessionLocal() as db:
        result = await rc.finish_block(
            db, user_id=1, session_id=session_id, next_chunk="c2"
        )
    # 收口后推进到下一块，状态回到 pending 等待阅读
    assert result["block_state"] == rc.BLOCK_PENDING
    assert result["next_chunk"] == "c2"


async def test_judge_unavailable_degrades_gracefully(monkeypatch: pytest.MonkeyPatch):
    async def fake_none(**_kwargs):
        return None

    monkeypatch.setattr(rc, "judge_answer", fake_none)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.submit_answer(
            db,
            user_id=1,
            session_id=session_id,
            prompt_text="Why?",
            spoken_text="I don't know.",
            chunk_ref="c3",
        )
    assert result["ok"] is False
    assert result["turn"]["outcome"] == rc.OUTCOME_SKIPPED


# ---------------- 出题（T1） ----------------


def test_clean_question_strips_fence_quotes_and_takes_first_question():
    assert (
        rc._clean_question('```json\n{"question": "Why did he go to jail?"}\n```')
        == "Why did he go to jail?"
    )
    assert rc._clean_question('  "What did she open?"  ') == "What did she open?"
    assert rc._clean_question(None) == ""
    assert rc._clean_question("No punctuation here") == "No punctuation here"


async def test_prepare_question_returns_from_first_available_channel(
    monkeypatch: pytest.MonkeyPatch,
):
    async def fake_deepext(_prompt):
        return "Why did the brother go to jail?"

    async def fake_local(_prompt):
        return None

    async def fake_deepseek(_prompt):
        return "Should not be called."

    monkeypatch.setattr(rc, "_question_via_deeptutor", fake_deepext)
    monkeypatch.setattr(rc, "_question_via_local", fake_local)
    monkeypatch.setattr(rc, "_question_via_deepseek", fake_deepseek)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.prepare_question(
            db,
            user_id=1,
            session_id=session_id,
            chunk_text="The five brothers lived with their father.",
            chunk_ref="c1",
            reference_points=["He picked an apple from the garden."],
            level="A2",
        )
    assert result["ok"] is True
    assert result["question"] == "Why did the brother go to jail?"
    assert result["chunk_ref"] == "c1"


async def test_prepare_question_degrades_when_all_channels_down(
    monkeypatch: pytest.MonkeyPatch,
):
    async def none_channel(_prompt):
        return None

    monkeypatch.setattr(rc, "_question_via_deeptutor", none_channel)
    monkeypatch.setattr(rc, "_question_via_local", none_channel)
    monkeypatch.setattr(rc, "_question_via_deepseek", none_channel)
    session_id = await _start_session()

    async with SessionLocal() as db:
        result = await rc.prepare_question(
            db,
            user_id=1,
            session_id=session_id,
            chunk_text="Some passage.",
        )
    assert result["ok"] is False
    assert result["reason"] == "question_unavailable"
    assert result["question"] == ""


async def test_prepare_question_rejects_unknown_session():
    async with SessionLocal() as db:
        with pytest.raises(KeyError):
            await rc.prepare_question(
                db,
                user_id=1,
                session_id="cmp_not_exists",
                chunk_text="x",
            )
