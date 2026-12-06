#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""AI 漫剧队列 · 多端协同认领层。

用「文件锁 + 租约」替代「看草稿 mtime 猜对方是否还在写」。
手机端自动化与电脑端手动线都走同一套协议，同一本书同一时刻只有一个写者。

权威源：_llm_work/progress/<书名>.json（每本书一个分片，写者互不覆盖）
派生汇总：handover_progress.json / draft_signatures.json（并集合并，幂等）
认领表：_llm_work/claims.json（入库，便于两端查看与审计）

用法（在 docs/ai漫剧 下运行）：
  python3 queue_claim.py status [--json]
  python3 queue_claim.py next --owner auto-632c9300 [--ttl 90] [--json]
  python3 queue_claim.py heartbeat <书名> --owner <ID> [--ttl 90]
  python3 queue_claim.py release <书名> --owner <ID> [--force]
  python3 queue_claim.py register <书名> --owner <ID> [--score 97.85] [--verdict PASS_HIGH]
  python3 queue_claim.py gc
  python3 queue_claim.py sync
  python3 queue_claim.py migrate
"""
from __future__ import annotations

import argparse
import fcntl
import glob
import hashlib
import json
import os
import sys
import tempfile
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
WORK = os.path.join(HERE, "_llm_work")
LOCK = os.path.join(WORK, ".claims.lock")
CLAIMS = os.path.join(WORK, "claims.json")
PROGRESS_DIR = os.path.join(WORK, "progress")
PROGRESS_JSON = os.path.join(WORK, "handover_progress.json")
SIG_JSON = os.path.join(WORK, "draft_signatures.json")
QUEUE_JSON = os.path.join(WORK, "rewrite_queue.json")
BATCH_DIR = os.path.join(WORK, "batches")
DRAFTS = os.path.join(WORK, "agent_drafts")
DEFAULT_TTL = 90
TZ = timezone(timedelta(hours=8))


def now():
    return datetime.now(TZ)


def iso(dt):
    return dt.isoformat(timespec="seconds")


def read_json(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def atomic_write(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-", suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(obj, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


class ClaimLock:
    """跨进程排他锁；同一工作区的两个写者天然互斥。"""

    def __enter__(self):
        os.makedirs(WORK, exist_ok=True)
        self.fd = os.open(LOCK, os.O_CREAT | os.O_RDWR, 0o644)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        os.close(self.fd)


def load_claims():
    d = read_json(CLAIMS, {"version": 1, "claims": {}})
    d.setdefault("version", 1)
    d.setdefault("claims", {})
    d["updated_at"] = iso(now())
    return d


def gc_locked(d):
    t = now()
    removed = []
    for book, c in list(d["claims"].items()):
        try:
            exp = datetime.fromisoformat(c["expires_at"])
        except Exception:
            exp = t
        if exp <= t:
            removed.append(book)
            del d["claims"][book]
    return removed


def pending_books():
    q = read_json(QUEUE_JSON, {"books": []})
    out = []
    for b in q.get("books", []):
        if b.get("status") == "pending" and b.get("novel"):
            try:
                p = float(b.get("percentile", 0))
            except (TypeError, ValueError):
                p = 0.0
            out.append((p, b["novel"]))
    out.sort()
    return [x[1] for x in out]


def candidate_books():
    done = set(read_json(PROGRESS_JSON, {"done": []}).get("done", []))
    out = []
    for f in sorted(glob.glob(os.path.join(BATCH_DIR, "batch_h_*.txt"))):
        with open(f, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                stem = os.path.basename(line).replace(".json", "")
                if stem and stem not in done and stem not in out:
                    out.append(stem)
    return out


def claim_book(d, book, owner, ttl, stage="writing"):
    t = now()
    d["claims"][book] = {
        "owner": owner,
        "stage": stage,
        "claimed_at": iso(t),
        "heartbeat": iso(t),
        "expires_at": iso(t + timedelta(minutes=ttl)),
    }


def emit(obj, as_json):
    if as_json:
        print(json.dumps(obj, ensure_ascii=False, indent=2))
    else:
        for k, v in obj.items():
            print("%s: %s" % (k, v if not isinstance(v, (list, dict)) else json.dumps(v, ensure_ascii=False)))


def cmd_status(args):
    with ClaimLock():
        d = load_claims()
        removed = gc_locked(d)
        save = bool(removed)
        if save:
            atomic_write(CLAIMS, d)
        pend = pending_books()
        cand = candidate_books()
        held = set(d["claims"])
        pend_free = [b for b in pend if b not in held]
        cand_free = [b for b in cand if b not in held]
        done = read_json(PROGRESS_JSON, {"done": []}).get("done", [])
        info = {
            "ok": True,
            "done_books": len(done),
            "active_claims": len(d["claims"]),
            "claims": d["claims"],
            "expired_cleaned": removed,
            "pending_queue": pend,
            "next_pending": pend_free[0] if pend_free else None,
            "next_new_book": cand_free[0] if cand_free else None,
            "remaining_new_books": len(cand_free),
        }
    if args.json:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    else:
        print("已登记完成: %d 部 | 未完成的书: %d 部 | 有效租约: %d" %
              (info["done_books"], info["remaining_new_books"], info["active_claims"]))
        print("低分重跑队列 pending: %d 部" % len(pend))
        if info["claims"]:
            print("\n当前认领：")
            for book, c in info["claims"].items():
                print("  %-38s owner=%-18s stage=%-10s 到期=%s" %
                      (book, c["owner"], c["stage"], c["expires_at"]))
        else:
            print("\n当前认领：无")
        print("\n下一本（重跑优先）: %s" % (info["next_pending"] or "无"))
        print("下一本（新书）    : %s" % (info["next_new_book"] or "无"))
        if removed:
            print("已清理过期租约: %s" % ", ".join(removed))
    return 0


def cmd_next(args):
    with ClaimLock():
        d = load_claims()
        removed = gc_locked(d)
        held = set(d["claims"])
        pend = [b for b in pending_books() if b not in held]
        cand = [b for b in candidate_books() if b not in held]
        book = pend[0] if pend else (cand[0] if cand else None)
        if not book:
            result = {"ok": False, "reason": "no_available_book",
                      "detail": "所有待处理书籍都已被有效租约占用，本轮跳过",
                      "expired_cleaned": removed}
            if args.json:
                print(json.dumps(result, ensure_ascii=False, indent=2))
            else:
                print("无可用书籍：全部已被认领，本轮跳过")
            return 2
        claim_book(d, book, args.owner, args.ttl)
        atomic_write(CLAIMS, d)
        c = d["claims"][book]
        result = {"ok": True, "book": book, "owner": args.owner,
                  "expires_at": c["expires_at"],
                  "kind": "rewrite" if pend else "new",
                  "expired_cleaned": removed}
    if args.json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    else:
        print("认领成功: %s（%s，租约至 %s）" %
              (book, "重跑" if pend else "新书", c["expires_at"]))
    return 0


def cmd_heartbeat(args):
    with ClaimLock():
        d = load_claims()
        gc_locked(d)
        c = d["claims"].get(args.book)
        if not c:
            print("ERROR: %s 无有效租约，请先 next 认领" % args.book, file=sys.stderr)
            return 1
        if c["owner"] != args.owner:
            print("ERROR: 租约属于 %s，不是 %s" % (c["owner"], args.owner), file=sys.stderr)
            return 1
        t = now()
        c["heartbeat"] = iso(t)
        c["expires_at"] = iso(t + timedelta(minutes=args.ttl))
        atomic_write(CLAIMS, d)
        exp = c["expires_at"]
    print("心跳续租: %s → %s" % (args.book, exp))
    return 0


def cmd_release(args):
    with ClaimLock():
        d = load_claims()
        c = d["claims"].get(args.book)
        if not c:
            print("无需释放: %s 当前无租约" % args.book)
            return 0
        if c["owner"] != args.owner and not args.force:
            print("ERROR: 租约属于 %s；确需强制释放加 --force" % c["owner"], file=sys.stderr)
            return 1
        del d["claims"][args.book]
        atomic_write(CLAIMS, d)
    print("已释放: %s" % args.book)
    return 0


def sync_locked():
    """从分片并集合并派生集中式汇总；重复执行结果一致，不怕并发覆盖。"""
    os.makedirs(PROGRESS_DIR, exist_ok=True)
    shards = {}
    for p in sorted(glob.glob(os.path.join(PROGRESS_DIR, "*.json"))):
        rec = read_json(p, {})
        stem = rec.get("stem") or os.path.basename(p)[:-5]
        if rec.get("done"):
            shards[stem] = rec

    hp = read_json(PROGRESS_JSON, {"note": "", "done": []})
    hp.setdefault("note", "融入式重写已完成的书（由 queue_claim.py 从 progress/ 分片并集派生）")
    merged = list(hp.get("done", []))
    for s in sorted(shards):
        if s not in merged:
            merged.append(s)
    hp["done"] = merged
    atomic_write(PROGRESS_JSON, hp)

    sigs = read_json(SIG_JSON, {})
    for s, rec in shards.items():
        if rec.get("chapters"):
            sigs.setdefault(s, {}).update(rec["chapters"])
    atomic_write(SIG_JSON, sigs)
    return len(merged), len(sigs)


def chapter_signatures(book):
    out = {}
    for n in range(1, 9):
        p = os.path.join(DRAFTS, "%s.ch%02d.md" % (book, n))
        if os.path.exists(p):
            with open(p, "rb") as f:
                out[str(n)] = hashlib.sha1(f.read()).hexdigest()
    return out


def cmd_register(args):
    with ClaimLock():
        d = load_claims()
        c = d["claims"].get(args.book)
        if c and c["owner"] != args.owner:
            print("ERROR: %s 的租约属于 %s，拒绝登记" % (args.book, c["owner"]), file=sys.stderr)
            return 1
        if not c:
            print("WARN: 未持有租约，按兼容模式登记（建议先 next 认领）", file=sys.stderr)

        chapters = chapter_signatures(args.book)
        rec = {
            "stem": args.book,
            "done": True,
            "registered_at": iso(now()),
            "owner": args.owner,
            "chapters": chapters,
        }
        if args.score is not None:
            rec["percentile"] = args.score
        if args.verdict:
            rec["verdict"] = args.verdict
        atomic_write(os.path.join(PROGRESS_DIR, args.book + ".json"), rec)

        d["claims"].pop(args.book, None)
        atomic_write(CLAIMS, d)
        n_done, n_sig = sync_locked()
    result = {"ok": True, "book": args.book, "chapters": len(chapters),
              "done_books": n_done, "signed_books": n_sig}
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


def cmd_migrate(args):
    """一次性把现有集中式登记转成分片（不覆盖已有分片）。"""
    with ClaimLock():
        hp = read_json(PROGRESS_JSON, {"done": []})
        sigs = read_json(SIG_JSON, {})
        os.makedirs(PROGRESS_DIR, exist_ok=True)
        made = []
        for s in hp.get("done", []):
            p = os.path.join(PROGRESS_DIR, s + ".json")
            if os.path.exists(p):
                continue
            atomic_write(p, {
                "stem": s, "done": True, "registered_at": iso(now()),
                "owner": "migrated", "chapters": sigs.get(s, {}),
            })
            made.append(s)
        n_done, n_sig = sync_locked()
    print("迁移分片 %d 个；汇总: done=%d, signed=%d" % (len(made), n_done, n_sig))
    if made:
        print("新增分片示例: %s" % ", ".join(made[:5]))
    return 0


def cmd_gc(args):
    with ClaimLock():
        d = load_claims()
        removed = gc_locked(d)
        atomic_write(CLAIMS, d)
    print("清理过期租约 %d 个%s" % (len(removed), ("：" + ", ".join(removed)) if removed else ""))
    return 0


def cmd_sync(args):
    with ClaimLock():
        n_done, n_sig = sync_locked()
    print("派生汇总完成: done=%d, signed=%d" % (n_done, n_sig))
    return 0


def main():
    ap = argparse.ArgumentParser(description="AI 漫剧队列多端协同认领层")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("status", help="查看全局状态（只读）")
    p.add_argument("--json", action="store_true")
    p.set_defaults(func=cmd_status)

    p = sub.add_parser("next", help="原子认领下一本书")
    p.add_argument("--owner", required=True)
    p.add_argument("--ttl", type=int, default=DEFAULT_TTL)
    p.add_argument("--json", action="store_true")
    p.set_defaults(func=cmd_next)

    p = sub.add_parser("heartbeat", help="续租")
    p.add_argument("book")
    p.add_argument("--owner", required=True)
    p.add_argument("--ttl", type=int, default=DEFAULT_TTL)
    p.set_defaults(func=cmd_heartbeat)

    p = sub.add_parser("release", help="释放租约")
    p.add_argument("book")
    p.add_argument("--owner", required=True)
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=cmd_release)

    p = sub.add_parser("register", help="登记完成（写分片 + 派生汇总 + 释放租约）")
    p.add_argument("book")
    p.add_argument("--owner", required=True)
    p.add_argument("--score", type=float, default=None)
    p.add_argument("--verdict", default=None)
    p.set_defaults(func=cmd_register)

    p = sub.add_parser("migrate", help="一次性迁移现有登记为分片")
    p.set_defaults(func=cmd_migrate)

    p = sub.add_parser("sync", help="从分片重建汇总（幂等）")
    p.set_defaults(func=cmd_sync)

    p = sub.add_parser("gc", help="清理过期租约")
    p.set_defaults(func=cmd_gc)

    args = ap.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
