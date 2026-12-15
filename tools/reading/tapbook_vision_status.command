#!/bin/bash
# Read-only status. Do not import the API or parse the full library to check progress.
set -eu
ssh -o BatchMode=yes -o ConnectTimeout=12 -o ServerAliveInterval=10 -o ServerAliveCountMax=2 acquireenglish \
  'cd /opt/acquireenglish/services/api && timeout 25s .venv/bin/python -' <<'PY'
from contextlib import closing
from datetime import datetime
from pathlib import Path
import sqlite3
import subprocess
from zoneinfo import ZoneInfo

from app.config import settings

unit = "ae-tapbook-raz-vl.service"
zone = ZoneInfo("Asia/Shanghai")
root = Path(settings.media_cache_dir).expanduser() / ".tapbook-vision"
ledger = root / "precompute.sqlite3"
phase = subprocess.run(["systemctl", "show", unit, "--property=SubState", "--value"],
                       capture_output=True, text=True, timeout=10).stdout.strip()
state = {
    "running": "处理中",
    "auto-restart": "等待重试",
    "failed": "任务异常停止，请检查服务日志",
}.get(phase, "已停止或尚未启动")
if (root / "precompute.pause").exists():
    state = "暂停"
print(datetime.now(zone).strftime("%Y-%m-%d %H:%M 北京时间"))
if not ledger.is_file():
    raise SystemExit(f"RAZ 离线识图  {state}，尚无记录。")
with closing(sqlite3.connect(ledger.resolve().as_uri() + "?mode=ro", uri=True)) as db:
    db.execute("BEGIN")
    cursor = db.execute("SELECT run_id,version,total,books,position,phase FROM progress "
                        "WHERE scope='raz-'").fetchone()
    if not cursor:
        raise SystemExit(f"RAZ 离线识图  {state}，尚无全量任务记录。")
    run, version, total, books, pos, stage = cursor
    where = "FROM work WHERE run_id=? AND book GLOB 'raz-*'"
    counts = dict(db.execute(f"SELECT state,count(*) {where} GROUP BY state", (run,)))
    recent = db.execute(f"SELECT book,page,updated {where} ORDER BY updated DESC,rowid DESC "
                        "LIMIT 180", (run,)).fetchall()
if stage == "finished":
    state = "本轮已结束"
elif phase == "running" and stage == "scanning":
    state = "核对已有结果"
print(f"RAZ 离线识图  {state}    {books:,} 本书，{total:,} 张图")
if pos and total:
    print(f"目录进度 {pos:,} / {total:,} 张   {pos/total:.2%}")
if recent:
    book, idx, stamp = recent[0]
    when = datetime.fromtimestamp(stamp, zone).strftime("%m-%d %H:%M:%S")
    print(f"最近写入于 {when}    {book} 第 {idx + 1} 张")
    print(f"该版本已检查 {sum(counts.values()):,} 张不同图片，"
          f"已入库 {counts.get('saved', 0):,} 张，"
          f"无足够画面依据 {counts.get('no_evidence', 0):,} 张，"
          f"格式异常 {counts.get('invalid', 0):,} 张。")
    intervals = [a[2] - b[2] for a, b in zip(recent, recent[1:])]
    if phase == "running" and len(intervals) >= 60 and max(intervals) < 90 and sum(intervals):
        print(f"近期实际处理速度约每小时 {3600*len(intervals)/sum(intervals):,.0f} 张，含等待时间。")
files = sum(1 for _ in (root / "offline" / version).glob("*.json"))
print(f"全库共 {files:,} 份离线结果，含以前批次，未计入原有云缓存。")
print("目录位置包含封面、空白页和重复图片，与可提问图片数不同。")
PY
