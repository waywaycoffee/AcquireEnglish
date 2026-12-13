"""Index locally collected public BV metadata into a separate editorial database.

Run from services/api: python scripts/index_bilibili_candidates.py SNAPSHOT
SNAPSHOT contains seeds.json keyed by BV and raw/<BV> detail responses.
No cookies, video files or playback credentials are stored.
"""
from __future__ import annotations

import argparse
import json
import re
import sqlite3
import unicodedata
from pathlib import Path

SERIES = {
    "影视学英语": ["Learn English With TV Series", "Learn English with Friends",
                   "Learn English with Movies", "老友记"],
    "少儿分级": ["Little Fox", "海尼曼", "English Singsing", "Steve and Maggie",
                   "Super Simple Songs", "Peppa Pig", "Bluey", "Kid's Box",
                   "Journey to the West", "小猪佩奇", "蓝色小考拉"],
    "发音训练": ["ETJ English", "Rachel's English", "Sounds American", "Pronunciation with Emma"],
    "新闻与听力": ["BBC Learning English", "6 Minute English", "VOA",
                     "English in a Minute", "BBC"],
    "商务英语": ["Business English Pod", "BEC"],
    "英文播客": ["RealLife English", "EnglishPod", "All Ears English"],
    "外教与街访": ["Actual English with Jennifer", "English with Lucy", "Speak English With Vanessa", "English Addict",
                     "Easy English", "EnglishClass101", "Bob the Canadian",
                     "mmmEnglish", "Oxford Online English", "engVid",
                     "English with Jennifer", "English with Anna", "English for Everyone"],
    "演讲与科普": ["TED-Ed", "National Geographic", "TED", "SciShow Kids"],
}
TOPICS = [
    ("游戏英语", "我的世界|原神|游戏|生化危机|博德之门|minecraft|fudgemonkey"),
    ("日常英语", "日常|生活|airport|慢速|everyday|talk in english"),
    ("少儿分级", "song|数字歌|西游记|儿歌"),
    ("演讲与科普", "地球脉动|our planet"),
    ("外教与街访", "lucy|跟着.+学英语"),
    ("影视学英语", "龙珠|美剧|电影|看剧|英剧|影视"),
    ("少儿分级", "分级阅读|短篇故事|儿歌|绘本|动画|少儿|启蒙|童话"),
    ("发音训练", "发音|音标|连读"),
    ("商务英语", "商务|职场|求职"),
    ("英文播客", "播客|podcast"),
    ("演讲与科普", "演讲|科学|科普|纪录片"),
    ("新闻与听力", "语感训练|新闻|听力|精听|听写"),
    ("外教与街访", "外教|街访|口语|会话|对话"),
    ("词汇与语法", "单词|词汇|语法|四级|六级"),
]


def normalize(text):
    return re.sub(r"[^a-z0-9一-龥]", "", unicodedata.normalize("NFKC", text).lower())


def classify(title, description):
    for source in (title, description[:500]):
        key = normalize(source)
        for topic, brands in SERIES.items():
            for name in brands:
                if name == "EnglishPod" and "englishpodcast" in key:
                    continue
                if len(name) <= 3:
                    if not re.search(r"(?<![a-z])" + name + r"(?![a-z])", source, re.I):
                        continue
                elif normalize(name) not in key:
                    continue
                return topic, name
    return next(((t, "") for t, pattern in TOPICS if re.search(pattern, title, re.I)),
                ("综合待审", ""))


SCHEMA = """
CREATE TABLE IF NOT EXISTS videos(
 bv TEXT PRIMARY KEY, title TEXT, uploader TEXT, mid INTEGER,
 topic TEXT, series TEXT, level TEXT, language TEXT,
 views INTEGER, likes INTEGER, pages INTEGER, checked INTEGER,
 state TEXT, review TEXT DEFAULT 'pending');
CREATE TABLE IF NOT EXISTS episodes(
 bv TEXT REFERENCES videos ON DELETE CASCADE, cid INTEGER, part INTEGER,
 title TEXT, seconds INTEGER, fingerprint TEXT, PRIMARY KEY(bv,cid));
CREATE INDEX IF NOT EXISTS episode_order ON episodes(bv,part);
CREATE INDEX IF NOT EXISTS episode_match ON episodes(fingerprint,seconds);
CREATE INDEX IF NOT EXISTS browse ON videos(state,topic,series);
CREATE VIEW IF NOT EXISTS eligible AS
 SELECT * FROM videos WHERE state='ready' AND views>10000 AND likes>200;
"""


def ingest(db, bv, seed, payload, checked):
    if not re.fullmatch(r"BV[A-Za-z0-9]{10}", bv):
        raise ValueError("Invalid BV")
    old = db.execute("SELECT checked FROM videos WHERE bv=?", (bv,)).fetchone()
    if old and old[0] > checked:
        return
    if payload.get("code") in (-404, 62002):
        db.execute("INSERT INTO videos(bv,title,state,checked) VALUES(?,?,'unavailable',?) "
                   "ON CONFLICT(bv) DO UPDATE SET state='unavailable',checked=excluded.checked",
                   (bv, seed.get("title", bv), checked))
        return
    d = payload["data"]
    stats = d["stat"]
    views, likes = stats["view"], stats["like"]
    pages = d["pages"]
    if (payload.get("code") != 0 or d["bvid"] != bv or stats["aid"] != d["aid"]
            or any(type(x) is not int or x < 0 for x in (views, likes))
            or not pages or len(pages) != d["videos"]
            or {p["page"] for p in pages} != set(range(1, len(pages)+1))):
        raise ValueError("Incomplete or mismatched detail")
    topic, series = classify(d["title"], d.get("desc") or "")
    values = (bv, d["title"], d["owner"]["name"], d["owner"]["mid"], topic, series,
              seed.get("level", ""), seed.get("lang", ""), views, likes, len(pages), checked)
    db.execute("""INSERT INTO videos(bv,title,uploader,mid,topic,series,level,language,
               views,likes,pages,checked,state) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'ready')
               ON CONFLICT(bv) DO UPDATE SET title=excluded.title,uploader=excluded.uploader,
               mid=excluded.mid,topic=excluded.topic,series=excluded.series,level=excluded.level,
               language=excluded.language,views=excluded.views,likes=excluded.likes,
               pages=excluded.pages,checked=excluded.checked,state='ready'""", values)
    db.execute("DELETE FROM episodes WHERE bv=?", (bv,))
    if views > 10000 and likes > 200:
        db.executemany("INSERT INTO episodes VALUES(?,?,?,?,?,?)", [
            (bv, p["cid"], p["page"], p["part"], p["duration"],
             normalize(re.sub(r"^【?\d+】?[. _-]*", "", p["part"])))
            for p in pages
        ])


def index(snapshot, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(target)
    db.execute("PRAGMA foreign_keys=ON")
    db.executescript(SCHEMA)
    seeds = json.loads((snapshot / "seeds.json").read_text(encoding="utf8"))
    for bv, seed in seeds.items():
        if not re.fullmatch(r"BV[A-Za-z0-9]{10}", bv):
            continue
        path = snapshot / "raw" / bv
        if not path.exists():
            path = path.with_suffix(".tmp")
        try:
            with db:
                ingest(db, bv, seed, json.loads(path.read_text(encoding="utf8")),
                       path.stat().st_mtime_ns)
        except (OSError, ValueError, KeyError, TypeError, sqlite3.IntegrityError):
            print("Pending:", bv)
    print(db.execute("SELECT topic,count(*),sum(pages) FROM eligible GROUP BY topic").fetchall())
    db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    parser.add_argument("--db", type=Path, default=Path("media/bilibili_candidates.sqlite3"))
    args = parser.parse_args()
    index(args.snapshot, args.db)
