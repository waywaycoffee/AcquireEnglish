from __future__ import annotations

import json
from pathlib import Path

from app.services import syllabus_books as sb


def test_catalog_lists_packaged_books():
    catalog = sb.build_catalog(refresh=True)
    assert catalog["count"] >= 20
    cet = next(item for item in catalog["items"] if item["id"] == "cet4_core")
    assert cet["wordCount"] == sb._word_count(sb.load_book_json("cet4_core"))
    assert "coverUrl" in cet
    ids = {item["id"] for item in catalog["items"]}
    assert "cet4_core" in ids
    assert "highfreq_2000" in ids
    assert "pep3_start_band" in ids
    assert "curriculum_k12" in ids
    assert "gaokao_core" in ids
    assert "foundation_ipa_48" in ids
    assert "chunks_conversational_1000" in ids


def test_catalog_filters_by_kind():
    words = sb.build_catalog(kind="word", refresh=True)
    assert all(item["kind"] == "word" for item in words["items"])
    foundation = sb.build_catalog(kind="foundation", refresh=True)
    assert all(item["kind"] == "foundation" for item in foundation["items"])
    assert foundation["count"] >= 5


def test_load_book_json():
    payload = sb.load_book_json("foundation_ipa_48")
    assert payload["id"] == "foundation_ipa_48"
    assert isinstance(payload.get("words"), list)
    assert len(payload["words"]) > 0
    assert sb.book_path("foundation_ipa_48").is_file()
    assert isinstance(sb.syllabus_data_root(), Path)


def test_vault_k12_books_are_in_the_catalog():
    import hashlib

    catalog = sb.build_catalog(kind="word", refresh=True)
    ids = {item["id"] for item in catalog["items"]}
    vault = [item for item in catalog["items"] if str(item["id"]).startswith("lilinji_")]
    assert len(vault) >= 300
    path = "2.中考/初中英语大纲词汇.xlsx"
    bid = "lilinji_" + hashlib.sha1(path.encode("utf-8")).hexdigest()[:16]
    assert bid in ids
    book = sb.load_book_json(bid)
    listed = next(item for item in catalog["items"] if item["id"] == bid)
    assert listed["wordCount"] == sb._word_count(book)
    assert book["examTag"] == "ZK"
    assert book["title"] == "初中英语大纲词汇"
    assert len(book["words"]) > 100
    pep = "1.全国各大教材版本中小学同步/人教版/人教版三年级起点三年级上.xlsx"
    pep_id = "lilinji_" + hashlib.sha1(pep.encode("utf-8")).hexdigest()[:16]
    pep_book = sb.load_book_json(pep_id)
    assert pep_book["examTag"] == "PEP"
    assert any(item["word"] == "ruler" for item in pep_book["words"])

    def lid(source_path: str) -> str:
        return "lilinji_" + hashlib.sha1(source_path.encode("utf-8")).hexdigest()[:16]

    samples = {
        "9.其他（更多）/KET核心词 巧记速练.xlsx": "KET",
        "9.其他（更多）/PET核心词 巧记速练.xlsx": "PET",
        "9.其他（更多）/FCE核心词 巧记速练.xlsx": "FCE",
        "7.雅思/雅思词汇真经.xlsx": "IELTS",
        "7.托福/TOEFL词汇.xlsx": "TOEFL",
        "8.国际英语/剑桥国际英语教程1.xlsx": "ORIGINAL",
        "8.国际英语/朗文国际英语教程(Side by Side)第1册.xlsx": "ORIGINAL",
        "2.高考/高考英语大纲词汇表.xlsx": "GK",
    }
    for source_path, tag in samples.items():
        book = sb.load_book_json(lid(source_path))
        assert book["examTag"] == tag, (source_path, book.get("examTag"))
        assert book["words"]
        assert lid(source_path) in ids
        listed = next(item for item in catalog["items"] if item["id"] == lid(source_path))
        assert listed["wordCount"] == sb._word_count(book)
    assert len(vault) >= 800


def test_catalog_index_counts_without_loading_word_arrays(monkeypatch, tmp_path: Path):
    compact = {
        "id": "tiny_book",
        "title": "Tiny",
        "kind": "word",
        "examTag": "ZK",
        "disclaimer": "mentions words but not the key",
        "words": [
            {"word": "alpha", "gloss": 'he said "word": "nope"'},
            {"word": "  ", "gloss": "blank"},
            {"word": "beta", "gloss": "ok"},
        ],
    }
    pretty = {
        "id": "pretty_book",
        "title": "Pretty",
        "kind": "foundation",
        "words": [{"word": "gamma", "gloss": "g"}],
    }
    strings = {
        "id": "string_book",
        "title": "Strings",
        "kind": "pattern",
        "words": [" hello ", "", "world"],
    }
    (tmp_path / "tiny_book.json").write_text(
        json.dumps(compact, ensure_ascii=False),
        encoding="utf-8",
    )
    (tmp_path / "pretty_book.json").write_text(
        json.dumps(pretty, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    (tmp_path / "string_book.json").write_text(
        json.dumps(strings, ensure_ascii=False),
        encoding="utf-8",
    )
    monkeypatch.setattr(sb, "syllabus_data_root", lambda: tmp_path)
    monkeypatch.setattr(sb, "_catalog_items", ())
    monkeypatch.setattr(sb, "_catalog_sig", None)

    catalog = sb.build_catalog(refresh=True)
    by_id = {item["id"]: item for item in catalog["items"]}
    assert by_id["tiny_book"]["wordCount"] == 2
    assert by_id["pretty_book"]["wordCount"] == 1
    assert by_id["pretty_book"]["kind"] == "foundation"
    assert by_id["string_book"]["wordCount"] == 2
    assert by_id["string_book"]["kind"] == "pattern"

    index = json.loads((tmp_path / ".catalog-index.json").read_text(encoding="utf-8"))
    blob = json.dumps(index, ensure_ascii=False)
    assert "alpha" not in blob
    assert "nope" not in blob
    assert "gloss" not in blob

    again = sb.build_catalog(refresh=True)
    assert again["count"] == catalog["count"]
    assert {item["id"]: item["wordCount"] for item in again["items"]} == {
        item["id"]: item["wordCount"] for item in catalog["items"]
    }
