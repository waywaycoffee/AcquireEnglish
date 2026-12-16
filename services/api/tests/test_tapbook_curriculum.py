"""The bilingual plan must survive the same provenance rules as on mobile."""

import json
import re

import pytest

from app.services.tapbook_curriculum import compile_lesson


def normalized(text):
    return re.sub("[^a-z0-9一-龥]+", " ", text.lower()).strip()


def validate(title, pages, level="M"):
    plan = compile_lesson(title, level, pages)
    assert plan and json.loads(json.dumps(plan)) == compile_lesson(title, level, pages)
    assert 2 <= len(plan["scenes"]) <= 8
    assert 1 <= len(plan["checks"]) <= 8
    indexes = [s["page"] for s in plan["scenes"]]
    assert indexes == sorted(set(indexes))
    prompts = []
    for item in [*plan["goals"], plan["reflection"]]:
        assert item["en"] and re.search("[一-龥]", item["zh"])
    for task in [*plan["scenes"], *plan["checks"]]:
        evidence = task.get("sentence") or task["evidence"]
        assert evidence in " ".join(pages[task["page"]].split())
        assert task["word"] in evidence
        for k in ("question", "explain"):
            assert task[k] and re.search("[一-龥]", task[k + "_zh"])
        prompts.extend((task["question"], task["question_zh"]))
        if "options" in task:
            choices = task["options"]
            assert 2 <= len(choices) <= 3
            assert len(set(map(normalized, choices))) == len(choices)
            correct = choices[task["correct_index"]]
            assert correct in evidence
            assert [o for o in choices if f" {normalized(o)} " in f" {normalized(evidence)} "] == [correct]
        else:
            assert task["model"] == evidence
            assert task["hint"] and task["hint_zh"]
            prompts.extend((task["follow_up"], task["follow_up_zh"]))
            if "answer" in task:
                assert task["answer"] in evidence
                for prompt in (task["question"], task["hint"]):
                    assert f" {normalized(task['answer'])} " not in f" {normalized(prompt)} "
    assert len(set(map(normalized, prompts))) == len(prompts)
    return plan


def test_poster_runs_into_body_and_blanks_preserve_physical_pages():
    pages = ["Barack Obama", "He was born in 1961.", "",
             "ORAV LOBAATTN OBAVEA ARAMA Barack giving an important speech "
             "OROBAMAOBAMA nASOBAMA ERRYA KARDE OBAMA OBAMA BA, Barack made a big speech in 2004.",
             "Barack speaking to the crowd Barack talked about peace.",
             "Photo credits. Here is a photo."]
    plan = validate("Barack Obama", pages)
    assert plan["genre"] == "biography"
    assert [s["page"] for s in plan["scenes"]] == [1, 3, 4]
    assert plan["scenes"][1]["sentence"] == "Barack made a big speech in 2004."
    assert plan["scenes"][1]["question"] == "What did Barack do in 2004?"
    assert "ORAV" not in str(plan) and "crowd" not in str(plan)


def test_instruction_book_excludes_metadata_and_never_invents_plot():
    pages = ["A Clown Face", "Written by Jo. Illustrated by Lee.", "First, paint a red nose.",
             "Then, draw a mouth.", "Next, put on a hat.", "Finally, add a flower.",
             "Circle the right answer. The clown fell down.",
             "A Clown Face Illustrated by Darcy Tom Correlation Fountas & Pinnell DRA Reading Recovery9-10"]
    plan = validate("A Clown Face", pages, "F")
    assert plan["genre"] == "sequence"
    assert [s["page"] for s in plan["scenes"]] == [2, 3, 4, 5]
    assert all(s["kind"] == "sequence" for s in plan["scenes"])
    assert not any(w in str(plan) for w in ("Darcy", "fell", "Fountas", "laugh"))


def test_story_reason_emotion_result_and_grammar_are_distinct():
    pages = ["The bird felt thirsty.", "She flew down because she saw a jar.",
             "The water was low, but she had an idea.", "She found a stone.",
             "The water rose, so she could drink."]
    plan = validate("The Bird", pages)
    assert plan["genre"] == "story"
    assert [s["kind"] for s in plan["scenes"]] == ["feeling", "cause", "contrast", "action", "cause"]
    assert plan["scenes"][0]["answer"] == "thirsty"
    assert "because" in plan["scenes"][1]["hint_zh"]
    assert "find" in plan["scenes"][3]["explain_zh"]
    assert all("answer" not in s for s in plan["scenes"][1:])


def test_long_information_book_keeps_diverse_pages_and_no_duplicate_prompts():
    pages = [f"Some birds can fly over {place}." for place in
             "trees rivers hills towns fields forests farms roads houses cars lakes mountains".split()]
    plan = validate("Flight", pages)
    assert plan["genre"] == "information"
    assert len(plan["scenes"]) == 2
    assert plan["scenes"][0]["page"] == 0 and plan["scenes"][-1]["page"] >= 10


@pytest.mark.parametrize("pages", [
    [], ["", "The Cat.", "The cat runs."],
    ["The cat runs.", "The cat runs."],
    ["Written by Lou.", "All rights reserved.", "NOW POSTER IS HERE."],
    ["The cat runs. It goes home.", "Focus Question. Where is the cat?"],
])
def test_insufficient_evidence_falls_back(pages):
    assert compile_lesson("The Cat", "A", pages) is None


def test_third_person_directions_keep_start_and_finish():
    pages = ["First, she puts on white face paint. What comes next?",
             "Next, she puts paint around her mouth.", "Next, she paints her eyelids.",
             "Next, she puts on big, fuzzy eyebrows.", "Then she paints big, pink circles on her cheeks.",
             "Next, she puts on her red nose.", "After putting on a red nose, she puts on a silly wig.",
             "Then she gets dressed. She puts on a polka-dot jacket and striped pants.",
             "At last the clown leaves the dressing room. Now it’s time to make kids laugh."]
    plan = validate("Getting ready", pages, "F")
    assert plan["genre"] == "sequence"
    assert plan["scenes"][0]["sentence"].startswith("First,")
    assert plan["scenes"][-1]["sentence"].startswith("At last")
    assert {"paint", "wig", "cheeks", "room"} <= {s["word"] for s in plan["scenes"]}
    assert not any(s["word"].lower() in {"first", "next", "then"} for s in plan["scenes"])


def test_simple_reader_selects_objects_and_varies_tasks():
    objects = "bed hat toy picture lamp cat book friend".split()
    plan = validate("Things", [f"Fred sees a {obj}." for obj in objects], "A")
    assert 2 <= len(plan["scenes"]) <= 4
    assert [s["word"] for s in plan["scenes"]][::len(plan["scenes"])-1] == ["bed", "friend"]
    assert all(s["word"] in objects and "page " not in s["question"] for s in plan["scenes"])
    assert sum("___" in c["question"] for c in plan["checks"]) <= 1


def test_two_sentences_ground_a_motive_and_the_answer():
    plan = validate("A life", ["Barack was born in 1961 in Hawaii.",
                              "Barack wanted to become a lawyer. He wanted to help change laws.",
                              "Barack made a big speech in 2004."])
    assert plan["scenes"][1]["question"] == "Why did Barack want to become a lawyer?"
    assert plan["scenes"][1]["model"] == "He wanted to help change laws."


def test_fable_keeps_character_feeling_and_reason():
    plan = validate("Fables", ["The stork ate easily because his long beak fit into the jar.",
                               "The crow had been flying all day, and he was very thirsty. He tried tipping the pitcher, but it was too heavy."])
    assert plan["scenes"][0]["kind"] == "cause"
    assert plan["scenes"][1]["answer"] == "thirsty"
    assert "crow" in plan["scenes"][1]["question"]


def test_biography_events_and_incomplete_dialogue():
    plan = validate("Life", [
        "Barack was born in 1961 in Hawaii.",
        "He moved to Chicago.",
        "He started to use his African name, Barack.",
        "He received the award for helping to make the world a better and more peaceful place.",
        "The goddess replied, “You are jealous of the nightingale, but you should not be.",
    ])
    assert [s["question"] for s in plan["scenes"]] == [
        "When was Barack born?", "Where did he move?",
        "Which name did he start to use?", "Why did he receive the award?",
    ]
    assert "goddess" not in str(plan)
