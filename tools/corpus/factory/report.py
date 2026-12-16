"""Offline budget estimates and read-only batch accounting."""
import json
import sqlite3
from pathlib import Path


def estimate(n, prompt=5000, completion=2000, cached=0):
    if not 0 <= cached <= prompt or min(n, completion) < 0:
        raise ValueError("用量错误")
    low = n * (prompt - cached + cached * 0.02 + 4 * completion) / 1e6
    return {"off_peak_cny": round(low, 6), "peak_cny": round(low * 2, 6)}


def report(db):
    for name, total, known, prompt, cached, completion in db.execute("""
        select c.name,count(*),count(u.prompt+u.completion),sum(u.prompt),
        sum(coalesce(u.cached,0)),sum(u.completion) from calls c
        left join usage u on c.id=u.call_id and u.model like 'deepseek%flash%'
        where c.name not glob 'gpu-*' group by c.name"""):
        yield dict(batch=name, reserved=total, flash_usage_known=known,
                   missing_or_other=total-known, prompt=prompt, cached=cached,
                   completion=completion, known_only=estimate(1,prompt,completion,cached) if known else None)


if __name__ == "__main__":
    with sqlite3.connect(Path(__file__).with_name("store.sqlite3").as_uri()+"?mode=ro", uri=True) as db:
        print(json.dumps(list(report(db)), indent=2))
