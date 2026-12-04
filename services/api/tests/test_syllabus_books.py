from __future__ import annotations

import json
from pathlib import Path

from app.services import syllabus_books as sb


def test_catalog_lists_packaged_books():
    catalog = sb.build_catalog(refresh=True)
    assert catalog["count"] >= 20
    hf = next(item for item in catalog["items"] if item["id"] == "highfreq_2000")
    assert hf["wordCount"] == sb._word_count(sb.load_book_json("highfreq_2000"))
    assert "coverUrl" in hf
    ids = {item["id"] for item in catalog["items"]}
    assert "highfreq_2000" in ids
    assert "pep3_start_band" in ids
    assert "curriculum_k12" in ids
    assert "gaokao_core" in ids
    assert "chunks_conversational_1000" in ids


def test_catalog_filters_by_kind():
    words = sb.build_catalog(kind="word", refresh=True)
    assert all(item["kind"] == "word" for item in words["items"])
    # 2026-12 拼读（foundation）词书已全量下架，改以 pattern 验证 kind 过滤
    pattern = sb.build_catalog(kind="pattern", refresh=True)
    assert all(item["kind"] == "pattern" for item in pattern["items"])
    assert pattern["count"] >= 1


def test_load_book_json():
    payload = sb.load_book_json("highfreq_2000")
    assert payload["id"] == "highfreq_2000"
    assert isinstance(payload.get("words"), list)
    assert len(payload["words"]) > 0
    assert sb.book_path("highfreq_2000").is_file()
    assert isinstance(sb.syllabus_data_root(), Path)


def test_vault_k12_books_are_in_the_catalog():
    import hashlib

    catalog = sb.build_catalog(kind="word", refresh=True)
    ids = {item["id"] for item in catalog["items"]}
    vault = [item for item in catalog["items"] if str(item["id"]).startswith("lilinji_")]
    assert len(vault) >= 50  # 高考精简后仍保留其他分类
    path = "2.中考/初中英语大纲词汇.xlsx"
    bid = "lilinji_" + hashlib.sha1(path.encode("utf-8")).hexdigest()[:16]
    assert bid in ids
    book = sb.load_book_json(bid)
    listed = next(item for item in catalog["items"] if item["id"] == bid)
    assert listed["wordCount"] == sb._word_count(book)
    assert book["examTag"] == "ZK"
    assert book["title"] == "初中英语大纲词汇"
    assert len(book["words"]) > 100
    # 小学段样本：人教版 PEP 系列已于 2026-12 全量下架，改用保留的新概念英语青少版
    nce = "8.新概念英语/新概念英语青少版1A.xlsx"
    nce_id = "lilinji_" + hashlib.sha1(nce.encode("utf-8")).hexdigest()[:16]
    nce_book = sb.load_book_json(nce_id)
    assert nce_book["examTag"] == "NCE-YLE"
    assert nce_id in ids
    assert nce_book["words"]

    def lid(source_path: str) -> str:
        return "lilinji_" + hashlib.sha1(source_path.encode("utf-8")).hexdigest()[:16]

    samples = {
        "9.其他（更多）/KET核心词 巧记速练.xlsx": "KET",
        "9.其他（更多）/PET核心词 巧记速练.xlsx": "PET",
        "9.其他（更多）/FCE核心词 巧记速练.xlsx": "FCE",
        "2.高考/高考英语大纲词汇表.xlsx": "GK",
    }
    for source_path, tag in samples.items():
        book = sb.load_book_json(lid(source_path))
        assert book["examTag"] == tag, (source_path, book.get("examTag"))
        assert book["words"]
        assert lid(source_path) in ids
        listed = next(item for item in catalog["items"] if item["id"] == lid(source_path))
        assert listed["wordCount"] == sb._word_count(book)
    assert len(vault) >= 50  # 高考精简后仍保留其他分类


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


def test_gaokao_selection_is_exact_and_retired_files_are_deleted():
    selection = json.loads(
        (Path(__file__).resolve().parents[3] / "tools/syllabus/gaokao_selection.json")
        .read_text(encoding="utf-8")
    )
    items = sb.build_catalog(refresh=True)["items"]
    assert {item["id"] for item in items if item["examTag"] == "GK"} == set(selection["kept_ids"])
    assert len(selection["kept_ids"]) == 10
    assert len(selection["retired"]) == 40
    for book in selection["retired"]:
        assert not sb.book_path(book["id"]).exists()
