#!/usr/bin/env python3
"""Confirmed KEEP 字幕补齐：DeepSeek 互译 → catalog 挂载 → ECS OSS 上架。

前置：用户已确认清单（默认读 tools/video/.work/ingest/confirm_list.json 的 KEEP）。
顺序：
  1) 单侧字幕 → DeepSeek zh2en / en2zh（ECS，密钥在 ECS .env）
  2) 写回 subtitle_*_rel + langs，sync catalog
  3) 在 ECS 把新媒体 rel push 到 OSS
  4) 双侧缺失：先尝试 B 站软字幕拉取；仍缺的留给 ASR（本脚本不默认跑 Whisper）

用法：
  python3 tools/video/backfill_confirmed_subs.py [--dry-run] [--skip-translate] [--skip-oss]
  python3 tools/video/ingest_video.py backfill-subs --ssh-host acquireenglish-ts
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parents[2]
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
TAXONOMY = REPO / "services" / "api" / "data" / "video_taxonomy.json"
CONFIRM = REPO / "tools" / "video" / ".work" / "ingest" / "confirm_list.json"
WORK = REPO / "tools" / "video" / ".work" / "ingest"
TRANSLATOR = REPO / "tools" / "subtitle" / "ecs_deepseek_translate_srt.py"
PUSH_HELPER = REPO / "tools" / "subtitle" / "push_srt_to_oss.py"
REMOTE_MEDIA = "/opt/acquireenglish/services/api/media"
REMOTE_API = "/opt/acquireenglish/services/api"


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def ssh(host: str, *args: str, timeout: int = 7200) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=25", host, *args],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def scp_to(host: str, local: Path, remote: str, timeout: int = 120) -> None:
    proc = subprocess.run(
        [
            "scp",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=25",
            str(local),
            f"{host}:{remote}",
        ],
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    if proc.returncode != 0:
        raise RuntimeError((proc.stderr or proc.stdout or "scp failed")[:400])


def load_keep_ids(confirm: Path) -> set[str]:
    if not confirm.is_file():
        raise SystemExit(f"confirm list missing: {confirm}")
    data = json.loads(confirm.read_text(encoding="utf-8"))
    ids = {
        str(x.get("id"))
        for x in (data.get("items") or [])
        if isinstance(x, dict) and x.get("bucket") == "KEEP" and x.get("id")
    }
    if not ids:
        raise SystemExit("confirm list has no KEEP rows")
    return ids


def softsub_status(row: dict[str, Any]) -> str:
    langs = {str(t).strip().lower() for t in (row.get("subtitle_langs") or [])}
    has_en = (
        bool(str(row.get("subtitle_en_rel") or "").strip())
        or "en" in langs
        or str(row.get("en_status") or "").lower() == "ready"
    )
    has_zh = (
        bool(str(row.get("subtitle_zh_rel") or "").strip())
        or "zh" in langs
        or str(row.get("zh_status") or "").lower() == "ready"
    )
    if has_en and has_zh:
        return "both"
    if has_en:
        return "en"
    if has_zh:
        return "zh"
    return "missing"


def build_jobs(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    jobs: list[dict[str, Any]] = []
    for row in rows:
        st = softsub_status(row)
        if st == "both":
            continue
        src = str(row.get("source_type") or "bilibili").strip().lower()
        ext = str(row.get("external_id") or "").strip()
        if not ext:
            continue
        en_rel = str(row.get("subtitle_en_rel") or "").strip() or f"subtitles/{src}/{ext}/en.srt"
        zh_rel = str(row.get("subtitle_zh_rel") or "").strip() or f"subtitles/{src}/{ext}/zh.srt"
        if st == "zh":
            jobs.append(
                {
                    "id": row["id"],
                    "direction": "zh2en",
                    "src_rel": zh_rel,
                    "dst_rel": en_rel,
                    "external_id": ext,
                }
            )
        elif st == "en":
            jobs.append(
                {
                    "id": row["id"],
                    "direction": "en2zh",
                    "src_rel": en_rel,
                    "dst_rel": zh_rel,
                    "external_id": ext,
                }
            )
    return jobs


def apply_results_to_catalog(
    cat: dict[str, Any],
    results: list[dict[str, Any]],
    jobs_by_id: dict[str, dict[str, Any]],
) -> int:
    by_id = {str(x.get("id")): x for x in (cat.get("items") or []) if isinstance(x, dict)}
    updated = 0
    for res in results:
        if not res.get("ok"):
            continue
        item_id = str(res.get("id") or "")
        row = by_id.get(item_id)
        job = jobs_by_id.get(item_id)
        if not row or not job:
            continue
        dst = str(res.get("dst_rel") or job.get("dst_rel") or "").lstrip("/")
        direction = str(job.get("direction") or "")
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        if direction == "zh2en":
            row["subtitle_en_rel"] = dst
            row["en_status"] = "ready"
            langs.add("en")
            if row.get("subtitle_zh_rel"):
                langs.add("zh")
        elif direction == "en2zh":
            row["subtitle_zh_rel"] = dst
            row["zh_status"] = "ready"
            langs.add("zh")
            if row.get("subtitle_en_rel"):
                langs.add("en")
        else:
            continue
        row["subtitle_langs"] = sorted(langs)
        notes = str(row.get("notes") or "")
        tag = "deepseek_translate"
        if tag not in notes:
            row["notes"] = (notes + " | " + tag).strip(" |")
        updated += 1
    return updated


def push_rels_on_ecs(host: str, rels: list[str]) -> tuple[int, int]:
    if not rels:
        return 0, 0
    rels_file = WORK / "oss_push_rels.txt"
    WORK.mkdir(parents=True, exist_ok=True)
    rels_file.write_text("\n".join(rels) + "\n", encoding="utf-8")
    scp_to(host, rels_file, "/tmp/ae_oss_push_rels.txt")
    # Prefer on-box repo script (Path(__file__).parents[2] must resolve to repo root)
    remote_push = "/opt/acquireenglish/tools/subtitle/push_srt_to_oss.py"
    if PUSH_HELPER.is_file():
        scp_to(host, PUSH_HELPER, remote_push)
    remote = (
        f"cd {REMOTE_API} && set -a && . ./.env && set +a && "
        f".venv/bin/python {remote_push} "
        f"--mode push --rels-file /tmp/ae_oss_push_rels.txt --media-root {REMOTE_MEDIA}"
    )
    proc = ssh(host, remote, timeout=1800)
    print(proc.stdout or "")
    if proc.returncode != 0:
        print(proc.stderr[-800:] if proc.stderr else "oss push failed", file=sys.stderr)
    # parse rough ok/fail from output
    ok = sum(1 for line in (proc.stdout or "").splitlines() if "上传 " in line and "→" in line)
    fail = sum(1 for line in (proc.stdout or "").splitlines() if "上传失败" in line or "缺失本地" in line)
    return ok, fail if proc.returncode == 0 else max(fail, 1)


def run_translate_on_ecs(host: str, jobs: list[dict[str, Any]], *, force: bool) -> list[dict[str, Any]]:
    """Run DeepSeek via nohup on ECS so SSH pipe kills / stalls cannot abort mid-batch."""
    WORK.mkdir(parents=True, exist_ok=True)
    jobs_path = WORK / "ds_jobs_live.json"
    jobs_path.write_text(json.dumps(jobs, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    scp_to(host, TRANSLATOR, "/tmp/ecs_deepseek_translate_srt.py")
    scp_to(host, jobs_path, "/tmp/ds_jobs_live.json")
    force_flag = " --force" if force else ""
    ssh(host, "rm -f /tmp/ae_ds_result_live.json /tmp/ae_ds_translate_live.log")
    start = (
        "nohup python3 /tmp/ecs_deepseek_translate_srt.py "
        "--jobs /tmp/ds_jobs_live.json "
        f"--media-root {REMOTE_MEDIA} "
        "--result /tmp/ae_ds_result_live.json "
        f"--batch 24{force_flag} "
        "> /tmp/ae_ds_translate_live.log 2>&1 & echo $!"
    )
    log(f"ECS DeepSeek translate (nohup) n={len(jobs)}")
    pid = (ssh(host, start).stdout or "").strip().splitlines()[-1].strip()
    deadline = time.time() + 6 * 3600
    while time.time() < deadline:
        state = (
            ssh(
                host,
                "if test -f /tmp/ae_ds_result_live.json; then echo DONE; "
                f"elif kill -0 {pid} 2>/dev/null; then echo RUN; else echo DEAD; fi",
            ).stdout
            or ""
        ).strip()
        if state == "DONE":
            break
        if state == "DEAD":
            exists = ssh(host, "test -f /tmp/ae_ds_result_live.json && echo YES || echo NO")
            if "YES" in (exists.stdout or ""):
                break
            tail = ssh(host, "tail -40 /tmp/ae_ds_translate_live.log || true").stdout
            raise RuntimeError(f"DeepSeek died without result\n{(tail or '')[-800:]}")
        time.sleep(20)
    else:
        raise RuntimeError("DeepSeek translate timed out")
    raw = ssh(host, "cat /tmp/ae_ds_result_live.json").stdout
    return json.loads(raw)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--confirm", type=Path, default=CONFIRM)
    ap.add_argument("--ssh-host", default="acquireenglish-ts")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--skip-translate", action="store_true")
    ap.add_argument("--skip-oss", action="store_true")
    ap.add_argument("--force", action="store_true", help="覆盖已有目标字幕")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    keep_ids = load_keep_ids(args.confirm)
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = [
        x
        for x in (cat.get("items") or [])
        if isinstance(x, dict) and str(x.get("id")) in keep_ids
    ]
    jobs = build_jobs(rows)
    if args.limit and args.limit > 0:
        jobs = jobs[: args.limit]

    status: dict[str, int] = {"both": 0, "en": 0, "zh": 0, "missing": 0}
    for r in rows:
        status[softsub_status(r)] = status.get(softsub_status(r), 0) + 1
    log(f"KEEP={len(rows)} softsub={status} translate_jobs={len(jobs)}")

    missing = [r for r in rows if softsub_status(r) == "missing"]
    if missing:
        log(f"both-missing={len(missing)} (softsub/ASR 另步；本命令只做 DeepSeek 单侧互译)")

    if args.dry_run:
        for j in jobs[:20]:
            print(json.dumps(j, ensure_ascii=False))
        if len(jobs) > 20:
            print(f"... +{len(jobs) - 20} more")
        return 0

    results: list[dict[str, Any]] = []
    if not args.skip_translate and jobs:
        # sync catalog first so ECS has purged DROP set
        scp_to(
            args.ssh_host,
            CATALOG,
            f"{REMOTE_API}/data/video_classified_catalog.json",
        )
        results = run_translate_on_ecs(args.ssh_host, jobs, force=args.force)
        ok_n = sum(1 for r in results if r.get("ok"))
        fail_n = len(results) - ok_n
        log(f"translate done ok={ok_n} fail={fail_n}")
        (WORK / "ds_result_live.json").write_text(
            json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
    elif args.skip_translate:
        # reuse last result if present
        cached = WORK / "ds_result_live.json"
        if cached.is_file():
            results = json.loads(cached.read_text(encoding="utf-8"))
            log(f"reuse cached results n={len(results)}")

    # fold prior ECS batch (if any) + known job maps
    prior_jobs_path = WORK / "ds_jobs.json"
    jobs_by_id = {str(j["id"]): j for j in jobs}
    if prior_jobs_path.is_file():
        for j in json.loads(prior_jobs_path.read_text(encoding="utf-8")):
            jobs_by_id.setdefault(str(j.get("id")), j)
    prior_res = ssh(args.ssh_host, "test -f /tmp/ae_ds_result.json && cat /tmp/ae_ds_result.json || echo []")
    try:
        prior_list = json.loads(prior_res.stdout or "[]")
        if isinstance(prior_list, list):
            results = list(prior_list) + results
    except Exception:  # noqa: BLE001
        pass

    # de-dupe by id: prefer ok+non-skipped
    merged: dict[str, dict[str, Any]] = {}
    for r in results:
        iid = str(r.get("id") or "")
        if not iid:
            continue
        prev = merged.get(iid)
        if prev is None:
            merged[iid] = r
            continue
        score = (1 if r.get("ok") else 0) + (0 if r.get("skipped") else 1)
        prev_score = (1 if prev.get("ok") else 0) + (0 if prev.get("skipped") else 1)
        if score >= prev_score:
            merged[iid] = r
    results = list(merged.values())

    # infer direction from dst when job map incomplete
    for r in results:
        iid = str(r.get("id") or "")
        job = jobs_by_id.get(iid)
        if job:
            continue
        dst = str(r.get("dst_rel") or "")
        if dst.endswith("/en.srt"):
            jobs_by_id[iid] = {
                "id": iid,
                "direction": "zh2en",
                "dst_rel": dst,
                "src_rel": dst.replace("/en.srt", "/zh.srt"),
            }
        elif dst.endswith("/zh.srt"):
            jobs_by_id[iid] = {
                "id": iid,
                "direction": "en2zh",
                "dst_rel": dst,
                "src_rel": dst.replace("/zh.srt", "/en.srt"),
            }

    updated = apply_results_to_catalog(cat, results, jobs_by_id)
    if updated:
        from datetime import datetime, timezone

        cat["generated_at"] = datetime.now(timezone.utc).isoformat()
        summary = cat.get("summary") if isinstance(cat.get("summary"), dict) else {}
        summary["deepseek_backfill_at"] = cat["generated_at"]
        summary["deepseek_backfill_updated"] = updated
        cat["summary"] = summary
        CATALOG.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        log(f"catalog updated rows={updated}")
        scp_to(
            args.ssh_host,
            CATALOG,
            f"{REMOTE_API}/data/video_classified_catalog.json",
        )

    if not args.skip_oss:
        rels = []
        for r in results:
            if not r.get("ok"):
                continue
            rel = str(r.get("dst_rel") or "").lstrip("/")
            if rel:
                rels.append(rel)
        # also push src side already on media if newly attached? dst only
        ok, fail = push_rels_on_ecs(args.ssh_host, sorted(set(rels)))
        log(f"oss push ok≈{ok} fail≈{fail} rels={len(set(rels))}")

    # refresh softsub inventory
    cat2 = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows2 = [x for x in cat2["items"] if str(x.get("id")) in keep_ids]
    inv: dict[str, int] = {}
    for r in rows2:
        inv[softsub_status(r)] = inv.get(softsub_status(r), 0) + 1
    log(f"KEEP softsub after: {inv}")
    print(json.dumps({"keep": len(rows2), "softsub": inv, "updated": updated}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
