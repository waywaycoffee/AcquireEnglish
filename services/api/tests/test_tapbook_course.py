"""Offline compilation never makes the detail route fetch images or ask a model."""
import json
from pathlib import Path

import pytest

from app.services import tapbook_course as course


@pytest.fixture
def sample(tmp_path: Path):
    directory = tmp_path / "raz-f-steps"
    directory.mkdir()
    lines = [
        "Draw a flower. Can you see it?", "Written by Pat.",
        "First, she puts on white face paint. Steps ¢ Level F 3",
        "Next, she paints her eyelids.", "Then she paints big, pink circles on her cheeks.",
        "At last the clown leaves the dressing room.", "Illustrated by Dee. Reading Recovery9-10.",
    ]
    book = {"book_id": directory.name, "title": "Steps", "level": "A2",
            "pages": [{"index": i + 1, "enText": line, "image": f"v1/p{i}.jpg"}
                      for i, line in enumerate(lines)]}
    (directory / "book.json").write_text(json.dumps(book))
    return directory, tmp_path / "cache", book


def test_offline_only_then_reuse(sample, monkeypatch):
    d, root, book = sample
    assert course.published(d.name, book, root=root) is None
    assert not root.exists()
    assert course.prepare(d, root)[0] == "ready"
    assert not root.exists()
    state, pack = course.prepare(d, root, publish=True)
    assert state == "published" and pack["genre"] == "sequence"
    assert pack["source_pages"][:2] == ["", ""]
    assert pack["source_pages"][2] == "First, she puts on white face paint."
    assert pack["source_pages"][-1] == ""
    assert len(pack["page_digest"]) == 64
    assert all(t["sentence"] in pack["source_pages"][t["page"]] for t in pack["scenes"])
    monkeypatch.setattr("app.services.tapbook_curriculum.compile_lesson", lambda *_: pytest.fail())
    assert course.prepare(d, root, ocr=True) == ("reused", pack)
    assert course.published(d.name, book, root=root) == pack
    assert json.loads((d / "book.json").read_bytes()) == book


@pytest.mark.parametrize(("field", "val"), [("image", "v2/p2.jpg"), ("enText", "Different.")])
def test_changed_edition_and_bad_cache_fall_back(sample, field, val):
    d, root, book = sample
    course.prepare(d, root, publish=True)
    assert course.published(d.name, book, root=root)
    old = book["pages"][2][field]
    book["pages"][2][field] = val
    assert course.published(d.name, book, root=root) is None
    book["pages"][2][field] = old
    file = next(root.rglob("*.json"))
    pack = json.loads(file.read_bytes())
    pack["scenes"][0]["sentence"] = "The clown fell."
    file.write_text(json.dumps(pack))
    assert course.published(d.name, book, root=root) is None
    file.write_text("{")
    assert course.published(d.name, book, root=root) is None
    assert course.prepare(d, root, publish=True)[0] == "published"


def test_insufficient_pages_never_publish(sample):
    d, root, book = sample
    for row in book["pages"][2:-2]:
        row["enText"] = ""
    (d / "book.json").write_text(json.dumps(book))
    assert course.prepare(d, root, publish=True) == ("needs_text", None)
    assert course.published(d.name, book, root=root) is None
    assert course.published("../raz-any", book, root=root) is None
