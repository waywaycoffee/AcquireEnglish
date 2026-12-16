"""Operator-only, compare-and-set semantic verdicts. Never generate or publish."""
import json
import sys
from pathlib import Path

if __package__:
    from . import engine as e
else:
    import engine as e


def verified(check):
    if not isinstance(check,dict) or type(check.get("safe")) is not bool:
        raise ValueError("需要安全结论")
    keys=("meaning","natural","useful","pedagogy")
    if any(type(check.get(k)) is not int or not 0<=check[k]<=100 for k in keys):
        raise ValueError("需要四项评分")
    issues=check.get("issues")
    if not isinstance(issues,list) or len(issues)>24 or any(
        not isinstance(s,str) or not 1<=len(s.strip())<=400 for s in issues
    ):
        raise ValueError("问题清单无效")
    if not e.passed(check) and not issues:
        raise ValueError("未通过时必须说明原因")
    return {k:check[k] for k in (*keys,"issues","safe")}


def save(db,req):
    check=verified(req["check"])
    jid=req["job"]
    with e.transaction(db):
        row=db.execute("""select j.status,j.draft,s.definition from job j
            join seed s on j.sense=s.id where j.id=?""",(jid,)).fetchone()
        if not row or not row["draft"] or e.digest(row["draft"])!=req["digest"] or (
            e.digest(row["definition"])!=req["definition_hash"]
        ):
            raise ValueError("版本不一致")
        last=db.execute("select stage,payload from event where job=? order by seq desc limit 1",(jid,)).fetchone()
        if last and last["stage"]=="independent_audit" and json.loads(last["payload"])==req:
            return row["status"]
        if row["status"]!="audit" or not last or last["stage"]!="doubao_work" or last["payload"]!=row["draft"]:
            raise ValueError("只允许审核待审豆包稿")
        status="review" if e.passed(check) else ("rewrite" if check["safe"] else "exception")
        if status=="review":
            for r in json.loads(row["draft"])["examples"]:
                h=e.digest(e.norm(r["english"]))
                if db.execute("select 1 from sentence where hash=? and job<>?",(h,jid)).fetchone():
                    raise ValueError("例句已被别的义项使用")
                db.execute("insert or ignore into sentence values(?,?)",(h,jid))
        db.execute("update job set status=?,audit=?,feedback=?,updated=? where id=?",
                   (status,e.enc(check),None if status=="review" else e.enc(check),e.now(),jid))
        db.execute("insert into event(job,stage,payload,ts) values(?,?,?,?)",
                   (jid,"independent_audit",e.enc(req),e.now()))
        return status


if __name__=="__main__":
    with e.connect(Path(__file__).with_name("store.sqlite3")) as db:
        for line in sys.stdin:
            try:
                print(e.enc(dict(status=save(db,json.loads(line)))),flush=True)
            except (ValueError,KeyError,TypeError) as exc:
                print(e.enc(dict(error=str(exc))),flush=True)
