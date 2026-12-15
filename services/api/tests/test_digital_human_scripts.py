from app.services import digital_human_scripts as dh


def test_sample_chunk_script_loads():
    script = dh.resolve_script(
        material_type="chunk",
        material_id="it_turns_out",
    )
    assert script is not None
    assert script["script_id"] == "chunk_it_turns_out_v1"
    assert len(script["segments"]) >= 3


def test_pregen_video_key_layout():
    assert (
        dh.pregen_video_key("chunk", "it_turns_out", 1)
        == "dh_video/chunk/it_turns_out/v1.mp4"
    )


def test_session_and_node_progress():
    script = dh.resolve_script(material_type="chunk", material_id="it_turns_out")
    assert script is not None
    session = dh.start_session(user_id=1, script=script, mode="simplex")
    sid = session["session_id"]
    updated = dh.complete_node(sid, node_id="demo1", score=82, is_passed=True)
    assert "demo1" in updated["completed_nodes"]
    assert updated["read_scores"]["demo1"]["is_passed"] is True


def test_duplex_topic_lock():
    off = dh.classify_duplex_input("今天天气不错", material_title="it turns out")
    assert off["action"] == "pullback"
    handoff = dh.classify_duplex_input("帮我写一篇作文")
    assert handoff["action"] == "handoff_tutor"
    on = dh.classify_duplex_input("这个和 run out 有什么区别")
    assert on["action"] == "answer"


def test_media_ready_script_signs_relative_baked_audio():
    script = {
        "script_id": "demo",
        "segments": [
            {
                "node_id": "intro",
                "narration": "看这一句。",
                "demo_text": "Look at this.",
                "narration_audio_url": "dh_scripts_tts/demo/intro-narr.mp3",
                "demo_audio_url": "https://cdn.example.com/x.mp3",
            }
        ],
    }
    ready = dh.media_ready_script(script)
    seg = ready["segments"][0]
    # Absolute URL passes through untouched; the relative key never leaks raw.
    assert seg["demo_audio_url"] == "https://cdn.example.com/x.mp3"
    assert seg["narration_audio_url"] != "dh_scripts_tts/demo/intro-narr.mp3"
    # Original payload is not mutated.
    assert script["segments"][0]["narration_audio_url"].startswith("dh_scripts_tts/")


def test_bake_skips_choice_demo_lines():
    from app.services import dh_voice_bake as bake

    assert bake._skip_demo({"question": {"is_choice": True}}) is True
    assert bake._skip_demo({"question": {"kind": "translate"}}) is True
    assert bake._skip_demo({"question": {"kind": "shadow"}}) is False
    assert bake._skip_demo({}) is False
