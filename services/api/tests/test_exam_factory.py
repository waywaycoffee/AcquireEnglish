"""试题工厂纯规则部分的自测：定位、构题、质检、入库字段。

不依赖模型与网络，只验证「答案由语料事实决定」这条底线没被破。
"""

from __future__ import annotations

import hashlib
import importlib.util
import json
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


def _load():
    path = ROOT / "tools" / "exam" / "exam_factory.py"
    spec = importlib.util.spec_from_file_location("exam_factory", path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


factory = _load()

UNITS = [
    {"word": "library", "gloss": "图书馆；藏书室", "cefr": "A1", "topic": "education",
     "example": "I borrowed three books from the library after school."},
    {"word": "shelf", "gloss": "架子；搁板", "cefr": "A1", "topic": "home",
     "example": "A small wooden shelf hangs above the sink."},
    {"word": "sink", "gloss": "水槽；洗涤池", "cefr": "A1", "topic": "home",
     "example": "The dishes are piled up in the sink again."},
    {"word": "borrow", "gloss": "借入；借用", "cefr": "A2", "topic": "education",
     "example": "May I borrow your pen for a moment?"},
    {"word": "pencil", "gloss": "铅笔", "cefr": "A1", "topic": "education",
     "example": "She sharpened her pencil before the test."},
    {"word": "test", "gloss": "测验；考试", "cefr": "A1", "topic": "education",
     "example": "The whole class passed the spelling test."},
]


def test_locate_handles_inflection():
    assert factory.locate("He borrows books weekly.", "borrow") == (3, 10)
    assert factory.locate("She studied hard yesterday.", "study") == (4, 11)
    assert factory.locate("No such word here.", "borrow") is None


def test_build_items_keeps_answer_factual():
    items = factory.build_items(UNITS, per_word=10, rng=random.Random(7))
    assert items, "至少应构出 1 道题"
    for item in items:
        texts = [o["text"] for o in item["options"]]
        assert len(texts) == 4 and len(set(texts)) == 4
        assert factory.BLANK in item["stem"]
        answer_text = next(o["text"] for o in item["options"] if o["key"] == item["answer"])
        assert answer_text == item["target"]
        # 原始例句里必须真的出现过目标词，空格是挖出来的而不是造的
        assert factory.locate(item["original_stem"], item["target"]) is not None


def test_qa_drops_option_leaking_into_stem():
    items = factory.build_items(UNITS, per_word=4, rng=random.Random(11))
    assert items
    broken = json.loads(json.dumps(items[0]))
    leak = next(o for o in broken["options"] if o["key"] != broken["answer"])
    # 保留空格，但把某个干扰项原文塞进题干：真实试卷里这类重复会让人一眼选出答案
    broken["stem"] = broken["stem"] + " " + leak["text"]
    kept, dropped = factory.qa([broken] + items[1:])
    assert dropped and dropped[0]["reason"] == "某选项已出现在题干原文"
    assert broken not in kept


def test_qa_is_idempotent_on_good_items():
    items = factory.build_items(UNITS, per_word=6, rng=random.Random(3))
    kept, dropped = factory.qa(items)
    assert kept and not dropped


def test_seed_rows_match_seed_schema():
    items = factory.build_items(UNITS, per_word=3, rng=random.Random(5))
    for item in items:
        item["analysis"] = "解析"
    rows = factory.to_seed_rows(items, paper_base=99)
    seed = ROOT / "shared" / "data" / "seeds" / "exam_questions.seed.jsonl"
    expect = set(json.loads(seed.read_text(encoding="utf-8").splitlines()[0]).keys())
    for row in rows:
        assert set(row.keys()) == expect
        assert row["q_type"] == "single"
        assert row["answer"] in {o["key"] for o in row["options"]}


def test_stem_dedup_within_batch():
    items = factory.build_items(UNITS * 2, per_word=20, rng=random.Random(13))
    stems = [hashlib.sha1(i["stem"].lower().encode()).hexdigest() for i in items]
    assert len(stems) == len(set(stems))
