from app.services.basic_lesson import to_papermorph_lesson


def test_to_papermorph_maps_scene_types():
    payload = to_papermorph_lesson(
        title="借书三词",
        lesson_id="basic_demo",
        scene_list=[
            {
                "type": "lecture",
                "title": "认识 borrow",
                "narration": "先看用法。",
                "demo_text": "I borrow a book.",
            },
            {
                "type": "quiz_spoken",
                "title": "跟读",
                "narration": "请跟读。",
                "demo_text": "I borrow a book.",
            },
            {
                "type": "summary",
                "title": "小结",
                "narration": "今天练了 borrow。",
                "demo_text": "",
            },
        ],
    )
    assert payload["player"] == "papermorph"
    assert payload["title"] == "借书三词"
    assert [s["kind"] for s in payload["scenes"]] == [
        "explain",
        "shadow",
        "summary",
    ]


def test_to_papermorph_from_dh_segments():
    payload = to_papermorph_lesson(
        title="",
        script={
            "title": "从脚本",
            "segments": [
                {
                    "kind": "explain",
                    "title": "A",
                    "narration": "n",
                    "demo_text": "Hi.",
                }
            ],
        },
    )
    assert payload["title"] == "从脚本"
    assert payload["scenes"][0]["kind"] == "explain"
