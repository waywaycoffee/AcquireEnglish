import sqlite3

import pytest

from scripts.index_bilibili_candidates import SCHEMA, classify, ingest

BV = "BV1234567890"


def sample(views=10001, likes=201):
    return {"code": 0, "data": {
        "bvid": BV, "aid": 1, "stat": {"aid": 1, "view": views, "like": likes},
        "title": "Learn English With TV Series 2025", "owner": {"name": "UP", "mid": 2},
        "videos": 2, "pages": [{"cid": i, "page": i, "part": str(i), "duration": 50}
                               for i in (1, 2)]}}


@pytest.fixture
def db():
    with sqlite3.connect(":memory:") as conn:
        conn.executescript(SCHEMA)
        yield conn


@pytest.mark.parametrize("views,likes", [(10000, 201), (10001, 200)])
def test_threshold(db, views, likes):
    ingest(db, BV, {}, sample(views, likes), 1)
    assert not db.execute("select * from eligible").fetchall()
    assert not db.execute("select * from episodes").fetchall()


def test_one_vote_per_bv_and_review_survives(db):
    ingest(db, BV, {}, sample(), 2)
    db.execute("update videos set review='verified'")
    ingest(db, BV, {}, sample(), 3)
    ingest(db, BV, {}, sample(0, 0), 1)
    assert db.execute("select series,review from eligible").fetchall() == [
        ("Learn English With TV Series", "verified")]
    assert db.execute("select count(*) from episodes").fetchone() == (2,)
    ingest(db, BV, {}, {"code": -404}, 4)
    assert not db.execute("select * from eligible").fetchall()


def test_partial_cannot_replace_valid_index(db):
    with db:
        ingest(db, BV, {}, sample(), 1)
    broken = sample()
    broken["data"]["pages"].pop()
    with pytest.raises(ValueError), db:
        ingest(db, BV, {}, broken, 2)
    assert db.execute("select count(*) from episodes").fetchone() == (2,)
    assert classify("600集", "youtube.com/user/LittleFoxKids/") == ("少儿分级", "Little Fox")
    assert classify("Animated English", "") != ("演讲与科普", "TED")
