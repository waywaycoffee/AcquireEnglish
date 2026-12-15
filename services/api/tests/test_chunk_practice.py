import asyncio
from types import SimpleNamespace

import pytest
from pydantic import ValidationError

from app.routers import chunk_practice as module


def test_practice_checks_inputs_and_exact_targets():
    chunks = ["look for", "pick up", "take a break"]
    lines = ["I look for my bag.", "I pick up my keys.", "I run.", "I take a break.", "I rest."]
    data = dict(title="A trip", sentences=lines, question="What do I find?")
    assert module.exercise(data, chunks)["story"] == " ".join(lines)
    with pytest.raises(ValueError):
        module.exercise(data, ["look for", "pick up", "take a brea"])
    with pytest.raises(ValidationError):
        module.Practice(chunks=chunks, sentences=lines, cefr="A2")


def test_exercise_throttles_and_refuses_incomplete_results(monkeypatch):
    async def fake_post(*args, **kwargs):
        return SimpleNamespace(raise_for_status=lambda: None, json=lambda: {})
    monkeypatch.setattr(module.httpx.AsyncClient, "post", fake_post)
    monkeypatch.setattr(module, "resolve_deepseek", lambda: dict(base="https://example.invalid", key="test", model="test"))
    monkeypatch.setattr(module, "_last", module.OrderedDict())
    body = module.Practice(chunks=["look for", "pick up", "take a break"],
                           sentences=["I look for it.", "I pick up a box.", "We take a break."], cefr="A2")
    for expected in [502, 429]:
        with pytest.raises(module.HTTPException) as error:
            asyncio.run(module.practice(body, SimpleNamespace(id=7)))
        assert error.value.status_code == expected


def test_daily_story_accepts_conjugated_be_but_requires_full_phrases():
    targets = ["be afraid of", "be good at", "by train"]
    lines = ["We went by train.", "I was afraid of thunder.", "My sister is good at singing.",
             "She sang a song.", "I smiled."]
    data = dict(title="The trip", sentences=lines, question="Who sang?")
    assert module.exercise(data, targets)["story"] == " ".join(lines)
    for invalid in ["I wasn't afraid.", "I was afraid for him.", "She misis afraid of rain."]:
        lines[1] = invalid
        with pytest.raises(ValueError):
            module.exercise(data, targets)
