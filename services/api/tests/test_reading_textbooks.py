import json
from pathlib import Path

from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.services import nce_curriculum as nce


def test_textbook_catalog_and_detail(tmp_path, monkeypatch):
    media = tmp_path / "media"
    monkeypatch.setattr(settings, "media_cache_dir", str(media))
    monkeypatch.setattr(
        settings, "media_public_base", "https://acquireenglish.example.com"
    )

    book_id = "beijing-g4-b"
    root = media / "reading" / "textbooks" / book_id
    audio = root / "audio"
    audio.mkdir(parents=True)
    (audio / "01.mp3").write_bytes(b"ID3")
    (root / "book.pdf").write_bytes(b"%PDF")
    book = {
        "book_id": book_id,
        "catalog_id": "k12-textbook:beijing:k12_g4:b",
        "title": "English · Grade 4 Book 2",
        "title_zh": "英语 四年级 下册",
        "edition": "北京版",
        "publisher": "北京出版社",
        "grade_id": "k12_g4",
        "stage": "primary",
        "volume": "下册",
        "level": "A1",
        "lessons": [
            {
                "seq": 1,
                "unit": 1,
                "unit_label": "Unit One",
                "lesson": 1,
                "kind": "lesson",
                "title": "What's Your Hobby",
                "audio_key": "01",
                "audio_relpath": "audio/01.mp3",
            }
        ],
    }
    (root / "book.json").write_text(
        json.dumps(book, ensure_ascii=False), encoding="utf-8"
    )
    catalog = {
        "version": 1,
        "count": 1,
        "books": [
            {
                "book_id": book_id,
                "catalog_id": book["catalog_id"],
                "grade_id": "k12_g4",
                "title_zh": book["title_zh"],
            }
        ],
    }
    (media / "reading" / "textbooks" / "catalog.json").write_text(
        json.dumps(catalog), encoding="utf-8"
    )

    client = TestClient(app)
    listed = client.get("/api/reading/textbooks", params={"grade_id": "k12_g4"})
    assert listed.status_code == 200
    body = listed.json()
    assert body["count"] == 1
    assert body["books"][0]["book_id"] == book_id

    detail = client.get(f"/api/reading/textbooks/{book_id}")
    assert detail.status_code == 200
    data = detail.json()
    assert data["pdf_url"].endswith(f"/media/reading/textbooks/{book_id}/book.pdf")
    assert data["lessons"][0]["audio_url"].endswith(
        f"/media/reading/textbooks/{book_id}/audio/01.mp3"
    )
    assert data["lessons"][0]["title"] == "What's Your Hobby"


def test_nce_curriculum_catalog_exposes_ingest_stats():
    client = TestClient(app)
    listed = client.get("/api/reading/textbooks", params={"grade_id": "nce"})
    assert listed.status_code == 200
    body = listed.json()
    assert body["count"] >= 4
    ids = {row["catalog_id"] for row in body["books"]}
    assert "k12-textbook:nce:nce:book1" in ids
    assert "k12-textbook:nce:nce:book4" in ids

    catalog = client.get("/api/reading/textbooks/curriculum/nce")
    assert catalog.status_code == 200
    meta = catalog.json()
    assert meta["series"] == "new-concept-english"
    assert len(meta["books"]) == 4
    assert "授权" in meta["disclaimer"] or "authorized" in meta["disclaimer"].lower()
    ingest = meta.get("ingest") or {}
    assert ingest.get("lesson_count_with_text", 0) >= 48  # at least Book 4

    book4 = client.get("/api/reading/textbooks/curriculum/nce/books/4")
    assert book4.status_code == 200
    idx = book4.json()
    assert idx["lesson_count_with_text"] == 48
    assert idx["lessons"][0]["has_text"] is True

    lesson = client.get("/api/reading/textbooks/curriculum/nce/books/4/lessons/1")
    assert lesson.status_code == 200
    pack = lesson.json()
    assert pack["schemaVersion"] == 1
    assert pack["book"] == 4
    assert pack["lesson"] == 1
    assert pack["sentences"]


def test_nce_player_serves_curriculum_manifest():
    client = TestClient(app)
    # Prefer a Book 4 lesson that is always present after ingest.
    resp = client.get(
        "/api/reading/nce-player/curriculum",
        params={"book": 4, "lesson": 1},
    )
    assert resp.status_code == 200
    data = resp.json()
    assert data["schemaVersion"] == 1
    assert data["source"] == "nce_curriculum"
    assert data["sentences"]
    assert data["lessonId"] == "nce-b4-l1"
    # No licensed audio in drop yet → play path stays text / Web Speech.
    assert data.get("tapRead") in {"none", "play_only", "live"}
    assert data.get("hasMedia") is False

    # doc_id path (auth required on /manifest — use curriculum route for anon smoke;
    # parse helper is covered below).
    assert nce.parse_nce_doc_id("nce-b2-l15") == (2, 15)
    assert nce.make_nce_doc_id(1, 3) == "nce-b1-l3"


def test_nce_audio_rel_normalizes_to_reading_namespace():
    assert (
        nce.normalize_lesson_audio_rel(1, "audio/001.mp3")
        == "nce/nce-book1/audio/001.mp3"
    )
    assert (
        nce.normalize_lesson_audio_rel(2, "nce/nce-book2/audio/015.wav")
        == "nce/nce-book2/audio/015.wav"
    )
    pack = {
        "schemaVersion": 1,
        "book": 1,
        "lesson": 1,
        "title": "Excuse Me!",
        "mode": "timeline",
        "audioRel": "audio/001.mp3",
        "tapRead": "play_only",
        "sentences": [
            {"id": "0", "en": "Excuse me!", "cn": "对不起！", "start": 0, "end": 0},
        ],
    }
    manifest = nce.lesson_to_player_manifest(pack)
    assert manifest["audioRel"] == "nce/nce-book1/audio/001.mp3"
    assert manifest["ossKey"] == "media/reading/nce/nce-book1/audio/001.mp3"
    assert manifest["hasMedia"] is True
    assert manifest["tapRead"] == "play_only"
    assert manifest["mode"] == "timeline"
