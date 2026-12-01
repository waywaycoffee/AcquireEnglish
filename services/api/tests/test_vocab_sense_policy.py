"""Polysemy / core-sense policy for serial manga prompts."""

from __future__ import annotations

from app.services.vocab_sense_policy import (
    POLYSEMY_CONSTRAINT_PROMPT,
    clamp_meaning_to_core,
    disambiguate_word,
    enrich_word_row,
    format_target_words_for_prompt,
    parse_core_senses,
    primary_meaning,
    sense_override_key,
)


def test_polysemy_prompt_mentions_freq_rank():
    assert "freq_rank=1" in POLYSEMY_CONSTRAINT_PROMPT
    assert "核心释义" in POLYSEMY_CONSTRAINT_PROMPT


def test_parse_core_senses_from_gloss():
    senses = parse_core_senses("n. 空气；气氛；态度")
    assert [s["meaning"] for s in senses] == ["空气", "气氛", "态度"]
    assert [s["freq_rank"] for s in senses] == [1, 2, 3]
    assert all(s["is_core"] for s in senses)


def test_primary_meaning_is_rank1():
    senses = parse_core_senses("空气；态度")
    assert primary_meaning(senses) == "空气"


def test_disambiguate_falls_back_to_rank1_without_context():
    word_dict = enrich_word_row({"word": "air", "meaning": "空气；态度"})
    picked = disambiguate_word("air", "他走进教室。", word_dict)
    assert picked["meaning"] == "空气"
    assert int(picked["freq_rank"]) == 1


def test_disambiguate_prefers_contextual_sense():
    word_dict = enrich_word_row({"word": "air", "meaning": "空气；态度"})
    picked = disambiguate_word(
        "air",
        "她高傲的态度让人不敢靠近。",
        word_dict,
        sim_threshold=0.01,
    )
    assert picked["meaning"] == "态度"


def test_clamp_rejects_out_of_pool_gloss():
    senses = parse_core_senses("空气；态度")
    assert clamp_meaning_to_core("曲调", senses) == "空气"


def test_format_target_words_for_prompt():
    rows = [enrich_word_row({"word": "air", "meaning": "空气；态度"})]
    line = format_target_words_for_prompt(rows)
    assert "air[核心:" in line
    assert "默认:空气" in line


def test_sense_override_key_stable():
    assert sense_override_key(
        book_id="cet4_core",
        chapter_num=3,
        lemma="Air",
        sentence_id="",
    ) == "cet4_core#3#air#*"
