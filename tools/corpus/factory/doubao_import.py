"""Private operator stdin only. No paid calls or approval path."""
import json
from pathlib import Path
import sys

if __package__:
    from . import engine as e
else:
    import engine as e


def validate(source, lesson):
    if not isinstance(lesson, dict) or lesson.get("phrase") != source["phrase"]:
        raise ValueError("表达与任务不符")
    card = e.validate(source,lesson)
    if any(len(row["answers"]) != 1 for row in card["examples"]):
        raise ValueError("请整组标记连续短语")
    if not any(row["scene"] in e.SCENES[:3] for row in card["examples"]):
        raise ValueError("至少一条家庭、校园或出行例句")
    return card


def ingest(db, item):
    with e.transaction(db):
        sid = item["sense"]
        jid = e.enqueue(db,sid)
        source = dict(db.execute("select * from seed where id=?",(sid,)).fetchone())
        if e.digest(source["definition"]) != item["fingerprint"]:
            raise ValueError("后台释义已变化，需重新派发")
        card = validate(source,item["lesson"])
        draft = e.enc(card)
        job = db.execute("select status,draft from job where id=?",(jid,)).fetchone()
        if job["draft"] == draft:
            return dict(job=jid,status=job["status"],duplicate=True)
        expected = item.get("replace")
        if expected:
            prior = db.execute(
                "select payload from event where job=? and stage='doubao_work' order by seq desc limit 1",
                (jid,),
            ).fetchone()
            if (job["status"] != "audit" or not prior or prior[0] != job["draft"]
                    or e.digest(job["draft"]) != expected):
                raise ValueError("原稿状态已更新，不可覆盖")
        elif job["status"] != "queued" or job["draft"]:
            raise ValueError("该义项已有其他任务，禁止覆盖")
        seen = {e.norm(r["english"]) for r in card["examples"]}
        for row in db.execute("select draft from job where id<>? and draft is not null and status!='rejected'",(jid,)):
            if any(e.norm(r["english"]) in seen for r in json.loads(row[0])["examples"]):
                raise ValueError("出现跨卡重复句，请改写")
        db.execute("update job set status='audit',attempts=1,draft=?,updated=? where id=?",
                   (draft,e.now(),jid))
        db.execute("insert into event(job,stage,payload,ts) values(?,?,?,?)",
                   (jid,"doubao_work",draft,e.now()))
        return dict(job=jid,status="audit",duplicate=False)


if __name__ == "__main__":
    with e.connect(Path(__file__).with_name("store.sqlite3")) as db:
        for line in sys.stdin:
            try:
                result = ingest(db,json.loads(line))
            except (ValueError, TypeError, KeyError) as exc:
                result = dict(error=str(exc))
            print(e.enc(result),flush=True)
