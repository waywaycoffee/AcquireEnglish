"""Private, reproducible Open English Wordnet candidate store. No app assets."""

from __future__ import annotations

import csv
import gzip
import hashlib
import os
import re
import shutil
import sqlite3
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from contextlib import closing
from pathlib import Path

SOURCE = "oewn-2026"
URL = "https://en-word.net/static/english-wordnet-2026.xml.gz"
LICENSE = "https://creativecommons.org/licenses/by/4.0/"
SHA = "4be64823834af267cb311995bcd46fca7a64f1c7d5b5f21c3fd747f78b861c5c"
FILE = "wordnet.sqlite3"
TOTAL = (38350, 41803, 31110)
PHRASE = re.compile(r"[a-z]+(?: [a-z]+){1,4}")
NOTICE = (
    "Open English Wordnet 2026 — The Open English WordNet Team. Based on Princeton University WordNet.\n"
    f"{URL}\nCC BY 4.0: {LICENSE}\n"
    "Modified: extracted lowercase ASCII phrases of two to five words, grouped senses, "
    "linked synonyms and ranked candidates. No endorsement implied.\n"
)

SCHEMA = """
CREATE TABLE metadata(name TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE candidate(
    id TEXT PRIMARY KEY, phrase TEXT UNIQUE NOT NULL, tokens INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'candidate' CHECK(status='candidate')
);
CREATE TABLE synset(
    id TEXT PRIMARY KEY, definition TEXT NOT NULL, category TEXT NOT NULL
);
CREATE TABLE sense(
    id TEXT PRIMARY KEY, candidate_id TEXT NOT NULL REFERENCES candidate(id),
    pos TEXT NOT NULL, synset_id TEXT NOT NULL REFERENCES synset(id)
);
CREATE INDEX sense_by_candidate ON sense(candidate_id);
CREATE INDEX sense_by_synset ON sense(synset_id);
CREATE TABLE member(
    synset_id TEXT NOT NULL REFERENCES synset(id), lemma TEXT NOT NULL,
    PRIMARY KEY(synset_id,lemma)
) WITHOUT ROWID;
CREATE VIEW lexical_senses AS
SELECT c.phrase,c.id AS candidate_id,s.id AS sense_id,s.pos,y.id AS synset_id,
       y.definition,y.category
FROM candidate c JOIN sense s ON c.id=s.candidate_id JOIN synset y ON y.id=s.synset_id;
"""


def _entries(stream, db):
    members = defaultdict(set)
    rows = []
    needed = set()
    ids = {}
    meta = {}
    for _, element in ET.iterparse(stream):
        if element.tag == "LexicalEntry":
            lemma = element.find("Lemma")
            word = lemma.attrib["writtenForm"]
            pos = lemma.attrib["partOfSpeech"]
            for sense in element.findall("Sense"):
                syn = sense.attrib["synset"]
                members[syn].add(word)
                if PHRASE.fullmatch(word):
                    cid = ids.setdefault(word, "wn." + word.replace(" ", "."))
                    needed.add(syn)
                    rows.append((sense.attrib["id"], cid, pos, syn))
            element.clear()
        elif element.tag == "Synset":
            # The pinned XML lists lexical entries before synsets.
            syn = element.attrib["id"]
            if syn in needed:
                definition = " ".join(
                    "".join(d.itertext()).strip() for d in element.findall("Definition")
                )
                if not definition:
                    raise ValueError("missing definition: " + syn)
                db.execute(
                    "INSERT INTO synset VALUES(?,?,?)",
                    (syn, definition, element.get("lexfile", "")),
                )
                db.executemany(
                    "INSERT INTO member VALUES(?,?)",
                    ((syn, w) for w in sorted(members[syn])),
                )
            element.clear()
        elif element.tag == "Lexicon":
            meta = element.attrib
    if (meta.get("id"), meta.get("version"), meta.get("license", "").rstrip("/")) != (
        "oewn",
        "2026",
        LICENSE.rstrip("/"),
    ):
        raise ValueError("unexpected Wordnet version or license")
    db.executemany(
        "INSERT INTO candidate(id,phrase,tokens) VALUES(?,?,?)",
        ((cid, w, w.count(" ") + 1) for w, cid in sorted(ids.items())),
    )
    db.executemany("INSERT INTO sense VALUES(?,?,?,?)", rows)
    notices = Path(__file__).with_name("chunks")
    db.executemany(
        "INSERT INTO metadata VALUES(?,?)",
        [
            ("source", SOURCE),
            (
                "LICENSE-OEWN.md",
                (notices / "LICENSE-OEWN.md").read_text(encoding="utf8"),
            ),
            (
                "WNDB_License.txt",
                (notices / "WNDB_License.txt").read_text(encoding="utf8"),
            ),
            ("sha256", SHA),
            ("attribution", NOTICE + meta["citation"]),
            ("license", LICENSE),
            ("url", URL),
        ],
    )


def _verify(db, expected):
    actual = tuple(
        db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
        for table in ("candidate", "sense", "synset")
    )
    if actual != expected or db.execute("PRAGMA foreign_key_check").fetchone():
        raise ValueError(f"incomplete Wordnet import: {actual}")
    if db.execute("SELECT value FROM metadata WHERE name='sha256'").fetchone() != (
        SHA,
    ):
        raise ValueError("wrong dictionary version")


def install(work, source=None):
    """Only the explicit import command may use the network. Replace atomically."""
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as temp:
        if source is None:
            source = Path(temp) / "source.xml.gz"
            with (
                urllib.request.urlopen(URL, timeout=120) as response,
                source.open("wb") as dest,
            ):
                shutil.copyfileobj(response, dest)
        if hashlib.sha256(source.read_bytes()).hexdigest() != SHA:
            raise ValueError("Wordnet SHA-256 mismatch, current index retained")
        path = Path(temp) / FILE
        with closing(sqlite3.connect(path)) as db:
            db.execute("PRAGMA foreign_keys=ON")
            db.executescript(SCHEMA)
            with db, gzip.open(source) as stream:
                _entries(stream, db)
                _verify(db, TOTAL)
        os.replace(path, work / FILE)


def load(work):
    path = work / FILE
    if not path.exists():
        return {}
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        _verify(db, TOTAL)
        result = {}
        for word, cid, sid, pos, syn in db.execute(
            "SELECT phrase,candidate_id,sense_id,pos,synset_id FROM lexical_senses ORDER BY phrase,sense_id"
        ):
            item = result.setdefault(word, {"id": cid, "senses": {}})
            item["senses"][sid] = {"pos": pos, "synset": syn}
        return result


def export(work, queue, decisions):
    """A separate private inventory including overlaps, never an API book."""
    known = defaultdict(set)
    for row in decisions:
        known[row["phrase"]].add(row["status"])
    with closing(sqlite3.connect(work / FILE)) as db:
        credit = db.execute(
            "SELECT value FROM metadata WHERE name='attribution'"
        ).fetchone()[0]
        (work / "wordnet-license.txt").write_text(credit + "\n", encoding="utf8")
        with (work / "wordnet-senses.csv").open(
            "w", encoding="utf-8-sig", newline=""
        ) as output:
            details = csv.writer(output)
            details.writerow(
                [
                    "候选编号",
                    "英文表达",
                    "词性",
                    "义项编号",
                    "同义词集",
                    "语义类别",
                    "英文释义",
                    "同组其他词条",
                ]
            )
            for row in db.execute("""
                SELECT l.candidate_id,l.phrase,l.pos,l.sense_id,l.synset_id,l.category,l.definition,
                       (SELECT group_concat(m.lemma,' | ') FROM member m
                        WHERE m.synset_id=l.synset_id AND m.lemma!=l.phrase)
                FROM lexical_senses l ORDER BY l.phrase,l.sense_id
            """):
                details.writerow(
                    [
                        "'" + x
                        if x and x.lstrip().startswith(("=", "+", "-", "@"))
                        else x
                        for x in row
                    ]
                )
        with (work / "wordnet-candidates.csv").open(
            "w", encoding="utf-8-sig", newline=""
        ) as f:
            writer = csv.writer(f)
            writer.writerow(
                [
                    "候选编号",
                    "英文表达",
                    "词性",
                    "义项数",
                    "本地匹配文本数",
                    "已有同形词审核状态",
                    "义项编号",
                    "来源",
                ]
            )
            for item in queue:
                if "lexical" not in item:
                    continue
                lex = item["lexical"]
                pos = sorted({x["pos"] for x in lex["senses"].values()})
                writer.writerow(
                    [
                        lex["id"],
                        item["phrase"],
                        " ".join(pos),
                        len(lex["senses"]),
                        item["count"],
                        ",".join(sorted(known.get(item["phrase"], ()))) or "待审",
                        " ".join(lex["senses"]),
                        SOURCE + " / CC BY 4.0",
                    ]
                )


def verify_csv(work, archive):
    """Check the prior two-table export independently of the XML reader."""
    import io
    import zipfile

    with closing(
        sqlite3.connect((work / FILE).resolve().as_uri() + "?mode=ro", uri=True)
    ) as db:
        observed = {}
        for phrase, pos, syn in db.execute(
            "SELECT phrase,pos,synset_id FROM lexical_senses"
        ):
            parts, all_syn, verbs = observed.setdefault(phrase, (set(), set(), set()))
            parts.add(pos)
            all_syn.add(syn)
            if pos == "v":
                verbs.add(syn)
        with zipfile.ZipFile(archive) as files:
            for name in ("verbs.csv", "other.csv"):
                with files.open(name) as raw:
                    for row in csv.DictReader(
                        io.TextIOWrapper(raw, encoding="utf-8-sig")
                    ):
                        phrase = row["英文表达"]
                        data = observed.pop(phrase, None)
                        if not data:
                            raise ValueError(f"missing or duplicate: {phrase}")
                        parts, all_syn, verbs = data
                        if (
                            set(row["词性"].split()) != parts
                            or set(row["全部义项编号"].split()) != all_syn
                            or int(row["动词义项数"]) != len(verbs)
                            or bool(verbs) != (name == "verbs.csv")
                        ):
                            raise ValueError(f"sense mismatch: {phrase}")
        if observed:
            raise ValueError(f"extra phrases: {len(observed)}")
