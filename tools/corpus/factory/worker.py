"""An operator authorizes a finite batch via stdin, never via the learning API."""

import fcntl
import json
import re
import sys
from pathlib import Path

if __package__:
    from . import engine as e
else:
    import engine as e


def start(path, request, ask=e.model, *, local=False):
    name = request["batch"]
    if name.startswith("gpu-") != local or (local and ask is e.model):
        raise ValueError("invalid inference route")
    ids = request["jobs"]
    limit = request["max_calls"]
    if (
        not re.fullmatch(r"[a-zA-Z0-9._-]{3,64}", name)
        or type(limit) != int
        or not isinstance(ids, list)
        or not 1 <= len(ids) <= 100
        or len(set(ids)) != len(ids)
    ):
        raise ValueError("invalid batch")
    with path.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with e.connect(path) as db:
            # The exclusive process lock is released on crash. Never resume an old grant.
            with e.transaction(db):
                db.execute("update budget set enabled=0 where enabled=1")
                for row in db.execute(
                    "select id from job where status='running'"
                ).fetchall():
                    claim = db.execute(
                        "select payload from event where job=? and stage='claim' order by seq desc limit 1",
                        (row["id"],),
                    ).fetchone()
                    if claim:
                        db.execute(
                            "update job set status=?,updated=? where id=?",
                            (json.loads(claim[0])["resume"], e.now(), row["id"]),
                        )
            for jid in ids:
                if not db.execute(
                    "select 1 from job where id=? and status in ('queued','audit','rewrite','deferred')",
                    (jid,),
                ).fetchone():
                    raise ValueError("not pending")
            e.authorize(db, name, ids, limit)
            try:
                for jid in ids:
                    row = db.execute(
                        "select draft,attempts from job where id=? and status='deferred'",
                        (jid,),
                    ).fetchone()
                    if row:
                        state = json.loads(
                            db.execute(
                                "select payload from event where job=? and stage='error' order by seq desc limit 1",
                                (jid,),
                            ).fetchone()[0]
                        )["resume"]
                        db.execute("update job set status=? where id=?", (state, jid))
                e.run(path, name, workers=1 if local else 2, ask=ask)
            finally:
                e.disable(db, name)
            return {
                "batch": name,
                "requests": db.execute(
                    "select count(*) from calls where name=?", (name,)
                ).fetchone()[0],
                "status": dict(
                    db.execute(
                        "select j.status,count(*) from job j join permit p on p.job=j.id where p.name=? group by j.status",
                        (name,),
                    )
                ),
            }


if __name__ == "__main__":
    print(e.enc(start(Path(__file__).with_name("store.sqlite3"), json.load(sys.stdin))))
