import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "shared"))

from companion_pack import script_for_lemma, scripts_for_lemmas
from app.services.corpus_retrieval import retrieve


def test_cup_script_is_a_corpus_cloze_not_a_new_sentence():
    script = script_for_lemma("cup")
    assert script is not None
    assert script["example"] == "This is a cup."
    assert script["gloss"] == "这是一个杯子。"
    start = script["questions"][0]
    assert start["step"] == "start"
    assert start["en"] == "This is a ____."
    assert start["answer"] == "cup"
    assert script["source"] == "corpus"
    assert all("buy" not in q["en"].lower() for q in script["questions"])


def test_unknown_word_has_no_script():
    assert script_for_lemma("zyzzxrock") is None
    assert scripts_for_lemmas(["zyzzxrock"]) == []


def test_retrieve_attaches_script_for_a_known_word():
    data = retrieve(
        {
            "material_type": "episode",
            "excerpt": "This is a cup on the table.",
            "atoms": ["cup"],
        }
    )
    assert data["matched"] is True
    scripts = data["companion_scripts"]
    assert scripts
    assert scripts[0]["lemma"] == "cup"
    assert scripts[0]["questions"][0]["answer"] == "cup"
