"""Local visual batch safety and resumption; no external calls."""

import io
import json
from unittest.mock import AsyncMock

from PIL import Image
import pytest

from app.config import settings
from app.services import tapbook_precompute as batch, tapbook_vision as vision

ROW = {
    "side": "whole", "confidence": 0.95, "word": "cat",
    "detail": "A black cat sits by a tree.",
    "question": "What color is the cat?", "hint": "Look under the tree.",
}


def image(spread=False, color="blue"):
    pic = Image.new("RGB", (600, 370) if spread else (300, 400), color)
    if spread:
        pic.paste("white", (266, 0, 334, 370))
    with io.BytesIO() as buf:
        pic.save(buf, format="JPEG")
        return buf.getvalue()


@pytest.fixture
def library(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "media_cache_dir", str(tmp_path))
    for name in ("observe", "_describe"):
        monkeypatch.setattr(vision, name, AsyncMock(side_effect=AssertionError("paid path")))
    root = tmp_path / "reading" / "tapbooks"
    root.mkdir(parents=True)
    books = [{"book_id": name} for name in ("raz-b-b", "mag-demo", "raz-aa-a")]
    (root / "catalog.json").write_text(json.dumps({"books": books}))
    for b in books:
        d = root / b["book_id"]
        d.mkdir()
        (d / "a.jpg").write_bytes(image(True))
        (d / "b.jpg").write_bytes(image())
        (d / "book.json").write_text(json.dumps({
            "pages": [None, {"image": "a.jpg"}, {"image": "b.jpg"}],
        }))
    cache = vision._cache_root()
    cache.mkdir()
    db = batch.journal(cache)
    yield db, batch.catalog()
    db.close()
    vision._describe.assert_not_awaited()
    vision.observe.assert_not_awaited()


def worker(review="YES"):
    async def handle(key, jpeg, prompt):
        if key.endswith("-review"):
            assert prompt.startswith(batch.VERIFY)
            return {"text": review}
        return {"text": json.dumps({"observations": [ROW]})}
    return type("Worker", (), {"infer": AsyncMock(side_effect=handle)})()


async def test_catalog_mapping_and_orientation(library):
    db, pages = library
    assert [p.book for p in pages] == ["raz-aa-a"] * 2 + ["raz-b-b"] * 2
    assert pages[0].index == 0 and pages[1].index == 1
    assert len(batch.catalog(prefix="")) == 6
    assert len(batch.catalog(book="mag-demo")) == 2
    with pytest.raises(ValueError):
        batch.catalog(book="../outside")
    w = worker()
    result = await batch.process(pages, db, w, limit=0, delay=0)
    assert result["saved"] == 2 and result["duplicate"] == 2
    assert w.infer.await_count == 6
    assert [r["side"] for r in vision.cached_illustrations(image(True))] == ["left", "right"]
    assert vision.cached_illustrations(image())[0]["side"] == "whole"
    assert batch.summary(db)["saved"]["images"] == 2
    resumed = await batch.process(pages, db, w, limit=0, delay=0)
    assert resumed["cache"] == 2 and w.infer.await_count == 6
    (pages[1].directory / pages[1].image).write_bytes(image(color="red"))
    assert (await batch.process(pages, db, w, limit=1))["saved"] == 1


async def test_rejected_does_not_publish_or_spend_again(library):
    db, pages = library
    assert (await batch.process(pages, db, worker("NO"), limit=1))["no_evidence"] == 1
    assert not vision.cached_illustrations(image(True))
    w = worker()
    assert (await batch.process(pages[:1], db, w))["review"] == 1
    w.infer.assert_not_awaited()
    assert (await batch.process(pages, db, w, retry=True, limit=1))["saved"] == 1


async def test_preview_pause_lease_and_changed_page(library):
    db, pages = library
    w = worker()
    result = await batch.process(pages, db, w, preview=True, limit=1)
    assert result["preview"] == 1 and not batch.summary(db)
    assert not vision.offline_path(image(True)).exists()
    metadata = pages[0].directory / "book.json"
    metadata.write_text('{"pages":[]}')
    assert (await batch.process(pages, db, w, limit=1))["changed"] == 1
    assert not vision.offline_path(image(True)).exists()
    (vision._cache_root() / "precompute.pause").touch()
    assert not await batch.process(pages, db, w)


async def test_protocol_fails_closed_on_mismatched_image(library):
    w = batch.GPUWorker()
    w.process = type("Proc", (), {"stdin": io.BytesIO()})()
    w.process.stdin.drain = AsyncMock()
    w.read = AsyncMock(return_value={"id": "different"})
    with pytest.raises(RuntimeError, match="Mismatched"):
        await w.infer("expected", b"some bytes", batch.PROMPT)


def test_invalid_caption_and_unanswerable_color():
    for row in (dict(ROW, confidence=0.6), dict(ROW, hint="Look in his hand."),
                dict(ROW, detail="The cat sits on a bench.")):
        assert batch.checked_row({"text": json.dumps([row])}, "whole") is None


async def test_empty_notes_and_sparse_text_never_reach_gpu(library):
    db, pages = library
    page = pages[0]
    pic = Image.new("RGB", (600, 360), "white")
    pic.paste("black", (400, 8, 480, 14))
    f = page.directory / page.image
    pic.save(f)
    w = worker()
    result = await batch.process([page], db, w, delay=0)
    assert result["no_evidence"] == 1
    w.infer.assert_not_awaited()
    pic.paste("red", (367, 50, 539, 235))
    pic.save(f)
    assert [side for side, _ in batch.panels(f.read_bytes())] == ["right"]


@pytest.mark.parametrize("detail, accepted", [
    ("A fish swims in blue water.", False),
    ("A blue fish swims in the water.", True),
    ("A fish is red.", True),
    ("A red boat passes a fish.", False),
])
def test_color_question_requires_evidence_for_the_asked_object(detail, accepted):
    row = dict(ROW, word="fish", question="What color is the fish?", detail=detail)
    assert bool(batch.checked_row({"text": json.dumps([row])}, "whole")) == accepted


async def test_local_singleton_still_needs_validation_and_review(library):
    db, pages = library
    text = json.dumps({"observations": ROW})
    with pytest.raises(ValueError):
        vision.parse_observations(text)
    assert batch.checked_row({"text": text}, "right") == dict(ROW, side="right")
    for invalid in (dict(ROW, confidence=.7), dict(ROW, detail="The cat has stripes.")):
        assert not batch.checked_row({"text": json.dumps({"observations": invalid})}, "whole")
    w = worker()
    w.infer.side_effect = [{"text": text}, {"text": "NO"}]
    assert (await batch.process([pages[1]], db, w, delay=0))["no_evidence"] == 1
    assert not vision.cached_illustrations(image())


async def test_resume_skips_isolated_bad_pages_before_good_one(library):
    db, pages = library
    for p, color in zip(pages, ["red", "blue", "orange", "purple"]):
        (p.directory / p.image).write_bytes(image(color=color))
    w = worker()
    w.infer.side_effect = [{"text": "{"}, {"text": "{}"}, {"text": ""},
                           {"text": json.dumps({"observations": ROW})}, {"text": "YES"}]
    result = await batch.process(pages, db, w, limit=0, delay=0)
    assert result["invalid"] == 3 and result["saved"] == 1
    resumed = worker()
    result = await batch.process(pages, db, resumed, limit=0, delay=0)
    assert result["review"] == 3 and result["cache"] == 1
    resumed.infer.assert_not_awaited()
    assert (await batch.process(pages[:1], db, resumed, retry=True, delay=0))["saved"] == 1
    assert batch.summary(db)["invalid"]["images"] == 2


async def test_empty_review_drops_only_its_own_panel(library):
    db, pages = library
    text = json.dumps({"observations": [ROW]})
    w = worker()
    w.infer.side_effect = [{"text": text}, {"text": ""}, {"text": text}, {"text": "YES"}]
    assert (await batch.process(pages, db, w, limit=1))["saved"] == 1
    assert [r["side"] for r in vision.cached_illustrations(image(True))] == ["right"]


async def test_transport_outage_does_not_reject_page(library):
    db, pages = library
    w = worker()
    w.infer.side_effect = RuntimeError("Worker disconnected")
    with pytest.raises(RuntimeError, match="disconnected"):
        await batch.process(pages, db, w)
    assert not batch.summary(db)
    assert (await batch.process(pages, db, worker(), limit=1))["saved"] == 1


async def test_oversize_page_skipped_without_inference(library, monkeypatch):
    db, pages = library
    monkeypatch.setattr(Image, "MAX_IMAGE_PIXELS", 1024)
    w = worker()
    result = await batch.process(pages, db, w)
    assert result["unreadable"] == 2 and result["duplicate"] == 2
    w.infer.assert_not_awaited()


async def test_continuously_invalid_model_output_stops_for_review(library):
    db, pages = library
    w = worker()
    w.infer.side_effect = None
    w.infer.return_value = {"text": ""}
    items = []
    for i in range(12):
        name = f"{i}.jpg"
        (pages[0].directory / name).write_bytes(image(color=(20 * i, 32, 128)))
        items.append(batch.Page(pages[0].book, i, pages[0].directory, name))
    with pytest.raises(SystemExit) as stop:
        await batch.process(items, db, w, delay=0, limit=0)
    assert stop.value.code == 65
    assert batch.summary(db)["invalid"]["images"] == 12


async def test_progress_pauses_then_resumes_without_reprocessing(library):
    db, pages = library
    marker = vision._cache_root() / "precompute.pause"
    statement = "SELECT phase,position,total,books FROM progress WHERE scope='raz-'"
    w = worker()
    infer = w.infer.side_effect

    async def pause(key, jpeg, prompt):
        marker.touch()
        return await infer(key, jpeg, prompt)

    w.infer.side_effect = pause
    await batch.process(pages, db, w, limit=0, delay=0, scope="raz-")
    assert db.execute(statement).fetchone() == ("paused", 1, 4, 2)
    marker.unlink()
    result = await batch.process(pages, db, worker(), limit=0, delay=0, scope="raz-")
    assert result["saved"] == result["cache"] == 1
    assert db.execute(statement).fetchone() == ("finished", 4, 4, 2)
    await batch.process(pages, db, w, preview=True, limit=1, scope="raz-")
    assert db.execute(statement).fetchone() == ("finished", 4, 4, 2)


async def test_bulk_resume_avoids_reads_but_rechecks_changes_and_broken_cache(library, monkeypatch):
    db, pages = library
    pages = pages[:2]
    await batch.process(pages, db, worker(), delay=0, limit=0, scope="raz-")
    # Represent two files published well before the first successful batch.
    with db:
        db.execute("UPDATE work SET updated=updated+10")
    original = vision._read_image
    with monkeypatch.context() as scoped:
        def unexpected_read(*args):
            raise AssertionError("unnecessary original read")
        scoped.setattr(vision, "_read_image", unexpected_read)
        result = await batch.process(pages, db, worker(), delay=0, limit=0, scope="raz-")
    assert result["cache"] == 2 and result["processed"] == 0
    vision.offline_path(image()).write_text("{}")
    assert (await batch.process(pages, db, worker(), delay=0, limit=0, scope="raz-"))["saved"] == 1
    changed = pages[0]
    with db:
        db.execute("UPDATE work SET updated=updated-10 WHERE page=0")
    (changed.directory / changed.image).write_bytes(image(color="brown"))
    result = await batch.process(pages, db, worker(), delay=0, limit=0, scope="raz-")
    assert result["saved"] == 1
    assert vision.cached_illustrations(original(changed.directory, changed.image))


async def test_new_gpu_results_prepare_lessons_and_backfill_is_interruptible(library):
    db, pages = library
    prepared = batch.tapbook_prepared
    assert (await batch.process(pages, db, worker(), limit=1))["saved"] == 1
    page = pages[0]
    items = prepared.cached_page(page.directory, page.image)
    assert [r["side"] for r in items] == ["left", "right"]
    assert all(set(r["lessons"]) == set(prepared.BANDS) for r in items)
    assert prepared.backfill(pressure=lambda: "io_pressure") == {"busy": 1}
    assert prepared.backfill()["reused"] == 2
    (vision._cache_root() / "lessons.pause").touch()
    assert prepared.backfill() == {"paused": 1}


async def test_lesson_write_failure_does_not_lose_vision_result(library, monkeypatch):
    db, pages = library
    def failure(row):
        raise OSError("no room")
    monkeypatch.setattr(batch.tapbook_prepared, "prepare", failure)
    assert (await batch.process(pages, db, worker(), limit=1))["saved"] == 1
    assert len(vision.cached_illustrations(image(True))) == 2
    assert batch.tapbook_prepared.backfill()["failed"] == 2
