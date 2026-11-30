"""Companion mode prompts: 随时问伴学 vs 每天一节课."""

from app.services import tutor_persona


def test_normalize_companion_mode():
    assert tutor_persona.normalize_companion_mode("ask") == "ask_anytime"
    assert tutor_persona.normalize_companion_mode("ask_anytime") == "ask_anytime"
    assert tutor_persona.normalize_companion_mode("guided") == "daily_lesson"
    assert tutor_persona.normalize_companion_mode("daily_lesson") == "daily_lesson"
    assert tutor_persona.normalize_companion_mode(None) == "ask_anytime"


def test_ask_anytime_prompt_is_lightweight():
    system = tutor_persona.build_chat_system(companion_mode="ask_anytime")
    assert "【爱快英语·伴学人格】" in system
    assert "随时问伴学" in system
    assert "不要布置作业" in system
    assert "正式课堂老师" not in system or "不是正式上课老师" in system


def test_daily_lesson_prompt_has_teach_practice_loop():
    system = tutor_persona.build_chat_system(companion_mode="daily_lesson")
    assert "每天一节课" in system
    assert "讲解示范" in system
    assert "脚手架" in system


def test_followups_differ_by_mode():
    ask = tutor_persona.followups_for_turn(
        reply="好的。", companion_mode="ask_anytime"
    )
    daily = tutor_persona.followups_for_turn(
        reply="好的。", companion_mode="daily_lesson"
    )
    assert "给我举个例子" in ask or "再讲细一点" in ask
    assert "我来跟读" in daily or "再示范一遍" in daily


def test_legacy_persona_marker_still_detected():
    assert tutor_persona._has_persona("【爱快英语·导师人格】\nx")
    assert tutor_persona._has_persona("【爱快英语·伴学人格】\nx")
