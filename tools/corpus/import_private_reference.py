"""Build a separate, local-only reference database. No publishing or sync."""

import argparse
import hashlib
import json
import os
import sqlite3
import tempfile
from pathlib import Path


def build(source, output):
    def document(name):
        return json.loads((source / (name + ".json")).read_text(encoding="utf8"))

    output.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=output.parent, suffix=".sqlite")
    os.close(fd)
    db = sqlite3.connect(tmp)
    try:
        db.execute("pragma user_version=1")
        db.execute("pragma foreign_keys=on")
        for alias, file, tables in (
            ("ex", "Examples", ["examples", "notes", "particle_ok", "view_ok"]),
            ("tg", "CardTags", ["tags"]),
            ("rel", "SemanticRelations", ["relations"]),
            ("cc", "ParticleCourseCards", ["course_cards"]),
        ):
            uri = (source / ("BuiltIn" + file + ".sqlite3")).resolve().as_uri()
            db.execute(f"attach database ? as {alias}", (uri + "?mode=ro&immutable=1",))
            for table in tables:
                db.execute(
                    f"create table main.{table} as select * from {alias}.{table}"
                )
        db.executescript("""
        create table cards(id text primary key, sense_id text unique, kind text, word text,
          english text, chinese text, level text, chapters text, search text);
        create table particles(id text primary key,title text,prototype text, scene text);
        create table perspectives(id text primary key,particle text references particles,title text, explanation text);
        create table nodes(id text primary key,perspective text references perspectives,title text, explanation text);
        create table links(node text references nodes,card_id text references cards,explanation text,primary key(node,card_id));
        create table supplements(name text primary key,payload text);
        create unique index by_example on examples(example_id);
        create index by_card on examples(card_id, position);
        create unique index by_tag on tags(card_id);
        create index by_source on relations(source_id,rank);
        create index by_link on links(card_id);
        create index by_word on cards(search);
        """)
        ids = dict(
            db.execute("select english, card_id from examples where source='original'")
        )
        for kind in ("PhrasalVerbs", "Collocations", "Idioms"):
            for entry in document("BuiltIn" + kind):
                for sense in entry["meanings"]:
                    key = ids[sense["examples"][0]["english"]]
                    stable = "ref." + hashlib.sha256(key.encode()).hexdigest()
                    db.execute(
                        "insert into cards values (?,?,?,?,?,?,?,?,?)",
                        (
                            key,
                            stable,
                            kind,
                            entry["word"],
                            sense["english"],
                            sense["chinese"],
                            json.dumps(sense.get("cefr_estimate"), ensure_ascii=False),
                            json.dumps(sense.get("chapters"), ensure_ascii=False),
                            " ".join(
                                t
                                for t in entry["word"].lower().split()
                                if t.strip(".") not in ("sth", "sb")
                            ),
                        ),
                    )
        for p in document("BuiltInParticleCourse")["particles"]:
            db.execute(
                "insert into particles values(?,?,?,?)",
                (p["id"], p.get("prototypeTitle"), p.get("prototype"), p.get("scene")),
            )
            for view in p["perspectives"]:
                db.execute(
                    "insert into perspectives values(?,?,?,?)",
                    (view["id"], p["id"], view["title"], view.get("explanation")),
                )
                for node in view["meanings"]:
                    db.execute(
                        "insert into nodes values(?,?,?,?)",
                        (
                            node["id"],
                            view["id"],
                            node["title"],
                            node.get("explanation"),
                        ),
                    )
                    for c in node["cards"]:
                        db.execute(
                            "insert into links values(?,?,?)",
                            (node["id"], c["id"], c.get("explanation")),
                        )
        for name in ("BuiltInStudyNotes", "BuiltInCollocationAliases", "DailyPuzzles"):
            db.execute(
                "insert into supplements values(?,?)",
                (name, json.dumps(document(name), ensure_ascii=False)),
            )
        for table, field in [
            ("relations", "target_id"),
            ("relations", "source_id"),
            ("tags", "card_id"),
            ("examples", "card_id"),
            ("course_cards", "card_id"),
        ]:
            if db.execute(
                f"select {field} from {table} except select id from cards limit 1"
            ).fetchone():
                raise ValueError(f"orphan in {table}.{field}")
        if db.execute(
            "select id from cards except select card_id from tags limit 1"
        ).fetchone():
            raise ValueError("missing tag")
        if db.execute(
            "select id from cards left join examples on card_id=id group by id having count(example_id)!=6 limit 1"
        ).fetchone():
            raise ValueError("incomplete examples")
        counts = {
            t: db.execute(f"select count(*) from {t}").fetchone()[0]
            for t in [
                "cards",
                "tags",
                "examples",
                "relations",
                "particles",
                "perspectives",
                "nodes",
                "links",
                "course_cards",
                "notes",
                "particle_ok",
                "view_ok",
            ]
        }
        if not counts["cards"] or db.execute("pragma integrity_check").fetchone() != (
            "ok",
        ):
            raise ValueError("invalid database")
        db.commit()
        db.close()
        os.replace(tmp, output)
        return counts
    finally:
        db.close()
        Path(tmp).unlink(missing_ok=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source", type=Path)
    ap.add_argument("output", type=Path)
    args = ap.parse_args()
    print(json.dumps(build(args.source, args.output), indent=2))
