"""Companion mode prompts: 随时问伴读 vs 素材精讲; material_type aliases."""

from app.services import tutor_persona


def test_normalize_companion_mode():
    assert tutor_persona.normalize_companion_mode("ask") == "ask_anytime"
    assert tutor_persona.normalize_companion_mode("ask_anytime") == "ask_anytime"
    assert tutor_persona.normalize_companion_mode("guided") == "daily_lesson"
    assert tutor_persona.normalize_companion_mode("daily_lesson") == "daily_lesson"
    assert tutor_persona.normalize_companion_mode(None) == "ask_anytime"


def test_normalize_material_type_aliases():
    assert tutor_persona.normalize_material_type("picture_book") == "tapbook"
    assert tutor_persona.normalize_material_type("Picture-Book") == "tapbook"
    assert tutor_persona.normalize_material_type("绘本") == "tapbook"
    assert tutor_persona.normalize_material_type("tapbook") == "tapbook"
    assert tutor_persona.normalize_material_type("episode") == "episode"
    assert tutor_persona.normalize_material_type("reading") == "reading"
    # Legacy / other types pass through.
    assert tutor_persona.normalize_material_type("chunk") == "chunk"
    assert tutor_persona.normalize_material_type("WORD") == "word"
    assert tutor_persona.normalize_material_type("") == ""
    assert tutor_persona.normalize_material_type(None) == ""


def test_ask_anytime_prompt_is_lightweight():
    system = tutor_persona.build_chat_system(companion_mode="ask_anytime")
    assert "【爱快英语·伴学人格】" in system
    assert "随时问伴读" in system
    assert "不要布置作业" in system
    assert "不是正式上课老师" in system


def test_daily_lesson_prompt_has_teach_practice_loop():
    system = tutor_persona.build_chat_system(companion_mode="daily_lesson")
    assert "素材精讲" in system
    assert "讲解示范" in system
    assert "脚手架" in system


def test_tapbook_persona_is_kid_friendly_and_page_local():
    system = tutor_persona.build_chat_system(
        companion_mode="ask_anytime",
        material_type="picture_book",
    )
    assert "点读绘本" in system or "图画书" in system
    assert "tapbook" in system
    assert "点一点" in system or "点读" in system
    assert "少布置作业" in system or "不要布置作业" in system
    assert "页面本地" in system or "本页" in system


def test_episode_and_reading_material_blocks():
    ep = tutor_persona.build_chat_system(material_type="episode")
    rd = tutor_persona.build_chat_system(material_type="reading")
    tb = tutor_persona.build_chat_system(material_type="tapbook")
    assert "当前素材类型：视频剧集" in ep
    assert "当前素材类型：阅读文章" in rd
    assert "当前素材类型：点读绘本" in tb
    assert "当前素材类型：点读绘本" not in ep
    assert "当前素材类型：点读绘本" not in rd


def test_followups_differ_by_mode():
    ask = tutor_persona.followups_for_turn(
        reply="好的。", companion_mode="ask_anytime"
    )
    daily = tutor_persona.followups_for_turn(
        reply="好的。", companion_mode="daily_lesson"
    )
    assert "给我举个例子" in ask or "再讲细一点" in ask
    assert "我来跟读" in daily or "再示范一遍" in daily


def test_tapbook_followups():
    chips = tutor_persona.followups_for_turn(
        reply="好的。",
        companion_mode="ask_anytime",
        material_type="tapbook",
    )
    assert any("怎么读" in c or "什么意思" in c or "再讲" in c for c in chips)


def test_warm_fallback_tapbook_alias():
    text = tutor_persona.warm_fallback_reply(
        message="这个词是什么意思？",
        material_id="monsters",
        material_type="picture_book",
        companion_mode="ask_anytime",
    )
    assert "绘本" in text
    assert "不布置作业" in text or "点" in text


def test_legacy_persona_marker_still_detected():
    assert tutor_persona._has_persona("【爱快英语·导师人格】\nx")
    assert tutor_persona._has_persona("【爱快英语·伴学人格】\nx")


def test_persona_docs_prefer_learn_loop_not_oral_coach():
    doc = tutor_persona.__doc__ or ""
    assert "learn-loop" in doc or "tutor/ask" in doc
    assert "oral_coach" in doc
    assert "primary" in doc.lower() or "Primary" in doc
