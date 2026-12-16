"""Machine interface over a private SSH channel or local Python call. No model grants here."""

import json
import re
import sys
from pathlib import Path

if __package__:
    from . import engine as e
    from .report import report
else:
    import engine as e
    from report import report

STATES = (
    "queued",
    "running",
    "rewrite",
    "audit",
    "review",
    "approved",
    "exception",
    "deferred",
    "rejected",
)


def field(req, name):
    v = req.get(name)
    if not isinstance(v, str) or not v.strip() or len(v) > 260:
        raise ValueError("请检查 " + name)
    return v.strip()


def drills(phrase, line, zh):
    e.text(phrase, "en")
    e.text(zh, "zh")
    item = e.exercise(phrase, line)
    return [
        {
            "kind": "cloze",
            "prompt": item["cloze"],
            "hint": zh,
            "answers": item["answers"],
        },
        {"kind": "recall", "prompt": zh, "reference": item["english"]},
        {"kind": "listen", "prompt": item["english"], "reference": zh},
    ]


def fetch(db, jid):
    row = db.execute(
        "select job.*,seed.phrase,seed.definition,seed.origin,seed.synset from job join seed on seed.id=job.sense where job.id=?",
        (jid,),
    ).fetchone()
    if not row:
        raise ValueError("任务不存在")
    item = dict(row)
    for k in ["draft", "audit"]:
        if item[k]:
            item[k] = json.loads(item[k])
    item["related"] = [
        dict(r)
        for r in db.execute(
            "select id,phrase from seed where synset=? and id<>? order by freq desc,id limit 6",
            (item["synset"], item["sense"]),
        )
    ]
    item["history"] = [
        dict(r)
        for r in db.execute(
            "select stage,ts from event where job=? order by seq", (jid,)
        )
    ]
    return item


def dispatch(db, req):
    if not isinstance(req, dict):
        raise ValueError("需要 JSON 对象")  # noqa: TRY004
    op = field(req, "op")
    if op == "stats":
        totals = dict(
            db.execute(
                "select count(distinct phrase) phrases,count(*) seeds,sum(definition!='') senses from seed"
            ).fetchone()
        )
        return dict(
            totals,
            costs=list(report(db)),
            jobs=dict(db.execute("select status,count(*) from job group by status")),
            requests=db.execute("select count(*) from calls").fetchone()[0],
            local_requests=db.execute("select count(*) from calls where name glob 'gpu-*'").fetchone()[0],
            enabled=db.execute(
                "select coalesce(sum(remaining),0) from budget where enabled=1 and name not glob 'gpu-*'"
            ).fetchone()[0],
            machine_checked_examples=db.execute(
                "select count(*) from sentence"
            ).fetchone()[0],
            draft_examples=db.execute(
                "select coalesce(sum(json_array_length(draft,'$.examples')),0) from job where draft is not null and status!='rejected'"
            ).fetchone()[0],
        )
    if op == "search":
        q = " ".join(field(req, "phrase").lower().split())
        return [
            dict(r)
            for r in db.execute(
                """select s.*,j.id job,j.status from seed s left join job j on j.sense=s.id and j.version=?
          where s.phrase=? or substr(s.phrase,1,length(?)+1)=?||' ' order by s.phrase=? desc,freq desc,s.phrase,s.id limit 50""",
                (e.VERSION, q, q, q, q),
            )
        ]
    if op == "analyze":
        line = e.text(field(req, "english"), "en")
        zh = e.text(field(req, "zh"), "zh")
        tokens = list(re.finditer(r"[a-zA-Z]+(?:['’][a-zA-Z]+)*", line))
        chunks = {}
        for i, left in enumerate(tokens):
            for right in tokens[i + 1 : i + 8]:
                words = line[left.start() : right.end()]
                if not re.fullmatch("[A-Za-z'’]+( [A-Za-z'’]+)+", words):
                    break
                chunks.setdefault(
                    words.lower().replace("’", "'"), (left.start(), right.end())
                )
        results = []
        for phrase, (start, end) in chunks.items():
            senses = [
                dict(r)
                for r in db.execute(
                    "select id,definition,origin from seed where phrase=? order by id",
                    (phrase,),
                )
            ]
            if not senses:
                continue
            marked = line[:start] + "[" + line[start:end] + "]" + line[end:]
            try:
                items = drills(line[start:end], marked, zh)
            except ValueError:
                continue
            results.append(
                {
                    "phrase": phrase,
                    "span": [start, end],
                    "senses": senses,
                    "exercises": items,
                }
            )
        return sorted(results, key=lambda r: r["span"][0] - r["span"][1])
    if op == "preview":
        overview = dispatch(db, dict(req, op="overview"))
        overview["cards"] = [fetch(db, j["id"]) for j in overview["jobs"]]
        return overview
    if op == "overview":
        return {
            "stats": dispatch(db, {"op": "stats"}),
            "jobs": dispatch(
                db,
                {
                    "op": "list",
                    "after": req.get("after", 0),
                    "status": req.get("status", ""),
                },
            ),
        }
    if op == "history":
        jid = field(req, "id")
        return [
            {"stage": r[0], "data": json.loads(r[1]), "time": r[2]}
            for r in db.execute(
                "select stage,payload,ts from event where job=? order by seq", (jid,)
            )
        ]
    if op == "exercises":
        return drills(field(req, "phrase"), field(req, "line"), field(req, "zh"))
    if op == "generate":
        ids = req.get("senses")
        if (
            not isinstance(ids, list)
            or not 1 <= len(ids) <= 100
            or not all(isinstance(i, str) and i for i in ids)
        ):
            raise ValueError("每次提交 1 至 100 个义项编号")
        with e.transaction(db):
            jobs = [e.enqueue(db, i) for i in dict.fromkeys(ids)]
        return [
            dict(r)
            for j in jobs
            for r in db.execute("select id,sense,status from job where id=?", (j,))
        ]
    if op == "define":
        phrase = " ".join(field(req, "phrase").lower().split())
        definition = e.text(field(req, "definition"), "en")
        if not re.fullmatch("[a-z']+( [a-z']+){1,7}", phrase):
            raise ValueError("请填写英文语块")
        e.text(phrase, "en")
        sid = "editor." + e.digest(e.enc([phrase, e.norm(definition)]))[:24]
        e.seed(db, [(sid, phrase, definition, "editor", 0, None)])
        return {"id": sid}
    if op == "get":
        return fetch(db, field(req, "id"))
    if op == "list":
        status = req.get("status", "")
        after = req.get("after", 0)
        if type(after) != int or after < 0 or status not in ("", *STATES):
            raise ValueError("筛选条件错误")
        return [
            dict(r)
            for r in db.execute(
                """select j.rowid cursor,j.id,j.sense,s.phrase,j.attempts,j.status,j.feedback,j.updated from job j join seed s on s.id=j.sense
            where j.rowid>? and (?='' or j.status=?) order by j.rowid limit 100""",
                (after, status, status),
            )
        ]
    if op == "repair":
        jid = field(req, "id")
        with e.transaction(db):
            job = fetch(db, jid)
            if job["status"] not in ("exception", "rewrite"):
                raise ValueError("仅可修订异常或退回的草稿")
            source = dict(
                db.execute("select * from seed where id=?", (job["sense"],)).fetchone()
            )
            revised = e.validate(source, req.get("lesson"))
            db.execute(
                "update job set status='audit',attempts=0,draft=?,feedback=NULL,audit=NULL,updated=? where id=?",
                (e.enc(revised), e.now(), jid),
            )
            db.execute(
                "insert into event(job,stage,payload,ts) values(?,?,?,?)",
                (jid, "repaired", e.enc(revised), e.now()),
            )
        return {"id": jid, "status": "audit"}
    if op == "decide":
        jid = field(req, "id")
        decision = field(req, "decision")
        note = field(req, "note")
        if decision not in ("approved", "rejected", "rewrite"):
            raise ValueError("审核操作错误")
        with e.transaction(db):
            r = db.execute("select status from job where id=?", (jid,)).fetchone()
            if (
                not r
                or r[0] not in ("review", "exception")
                or (r[0] == "exception" and decision == "approved")
            ):
                raise ValueError("只有通过机器复核的待审卡可批准")
            if decision != "approved":
                db.execute("delete from sentence where job=?", (jid,))
            db.execute(
                "update job set status=?,feedback=?,updated=?,attempts=case when ?='rewrite' then 0 else attempts end where id=?",
                (decision, note, e.now(), decision, jid),
            )
            db.execute(
                "insert into event(job,stage,payload,ts) values(?,?,?,?)",
                (jid, "editor-" + decision, e.enc(note), e.now()),
            )
        return {"status": decision}
    if op == "export":
        ids = req.get("ids")
        if (
            not isinstance(ids, list)
            or not 1 <= len(ids) <= 100
            or not all(isinstance(i, str) for i in ids)
        ):
            raise ValueError("需要 1 至 100 个任务编号")
        cards = [fetch(db, i) for i in dict.fromkeys(ids)]
        if any(c["status"] != "approved" for c in cards):
            raise ValueError("导出只接受已人工批准的卡片")
        return {
            "schema": e.VERSION,
            "license": "Open English Wordnet 2026 / Princeton WordNet. See LICENSE-OEWN.md and WNDB_License.txt for terms. Examples newly generated.",
            "cards": [c["draft"] for c in cards],
        }
    raise ValueError("未知操作")


if __name__ == "__main__":
    with e.connect(Path(__file__).with_name("store.sqlite3")) as db:
        try:
            print(e.enc({"result": dispatch(db, json.load(sys.stdin))}))
        except ValueError as exc:
            print(e.enc({"error": str(exc)}))
