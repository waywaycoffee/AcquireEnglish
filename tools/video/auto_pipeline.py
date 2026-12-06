#!/usr/bin/env python3
"""Fully automatic post-confirm pipeline for KEEP rows.

Human gate (once): confirm KEEP/DROP for *new* candidates.
After KEEP is confirmed, this runs without a second confirm:

  1) Bilibili softsub pull for both-missing
  2) DeepSeek zh↔en for one-sided softsubs (ECS, nohup + poll)
  3) Catalog attach + OSS push for ready SRTs
  4) skill-analyze --reanalyze --write-catalog (classification refresh only)

Usage:
  python3 tools/video/auto_pipeline.py --ssh-host acquireenglish-ts
  python3 tools/video/ingest_video.py auto-pipeline --ssh-host acquireenglish-ts
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools" / "video"))

from backfill_confirmed_subs import (  # noqa: E402
    CONFIRM,
    CATALOG,
    REMOTE_API,
    REMOTE_MEDIA,
    TRANSLATOR,
    WORK,
    apply_results_to_catalog,
    build_jobs,
    load_keep_ids,
    log,
    push_rels_on_ecs,
    scp_to,
    softsub_status,
    ssh,
)

SOFTSUB_FETCH = REPO / "tools" / "video" / "fetch_missing_softsubs_ecs.py"


def inventory(rows: list[dict[str, Any]]) -> dict[str, int]:
    out = {"both": 0, "en": 0, "zh": 0, "missing": 0}
    for r in rows:
        out[softsub_status(r)] = out.get(softsub_status(r), 0) + 1
    return out


def keep_rows(cat: dict[str, Any], keep_ids: set[str]) -> list[dict[str, Any]]:
    return [
        x
        for x in (cat.get("items") or [])
        if isinstance(x, dict) and str(x.get("id")) in keep_ids
    ]


def apply_media_files_to_catalog(
    cat: dict[str, Any],
    keep_ids: set[str],
    *,
    host: str,
) -> tuple[int, list[str]]:
    """Salvage EN/ZH files already on ECS media into catalog rows."""
    script = r"""
import json
from pathlib import Path
media=Path("/opt/acquireenglish/services/api/media")
keep=set(json.loads(Path("/tmp/ae_keep_ids.json").read_text()))
cat=json.loads(Path("/opt/acquireenglish/services/api/data/video_classified_catalog.json").read_text())
found=[]
for row in cat.get("items") or []:
    if row.get("id") not in keep: continue
    src=str(row.get("source_type") or "bilibili")
    ext=str(row.get("external_id") or "").strip()
    if not ext: continue
    base=media/"subtitles"/src/ext
    en=base/"en.srt"; zh=base/"zh.srt"
    entry={"id":row["id"],"external_id":ext,"src":src}
    if en.is_file() and en.stat().st_size>0:
        entry["en_rel"]=f"subtitles/{src}/{ext}/en.srt"
    if zh.is_file() and zh.stat().st_size>0:
        entry["zh_rel"]=f"subtitles/{src}/{ext}/zh.srt"
    if entry.get("en_rel") or entry.get("zh_rel"):
        found.append(entry)
print(json.dumps(found, ensure_ascii=False))
"""
    keep_path = WORK / "ae_keep_ids.json"
    WORK.mkdir(parents=True, exist_ok=True)
    keep_path.write_text(json.dumps(sorted(keep_ids)), encoding="utf-8")
    scp_to(host, keep_path, "/tmp/ae_keep_ids.json")
    scp_to(host, CATALOG, f"{REMOTE_API}/data/video_classified_catalog.json")
    Path("/tmp/ae_scan_media.py").write_text(script, encoding="utf-8")
    scp_to(host, Path("/tmp/ae_scan_media.py"), "/tmp/ae_scan_media.py")
    proc = ssh(host, "python3 /tmp/ae_scan_media.py")
    if proc.returncode != 0:
        raise RuntimeError((proc.stderr or proc.stdout or "scan failed")[:400])
    found = json.loads(proc.stdout.strip().splitlines()[-1])
    by_id = {str(x.get("id")): x for x in (cat.get("items") or []) if isinstance(x, dict)}
    updated = 0
    rels: list[str] = []
    for hit in found:
        row = by_id.get(str(hit.get("id")))
        if not row:
            continue
        langs = {str(t).lower() for t in (row.get("subtitle_langs") or [])}
        changed = False
        if hit.get("en_rel") and not softsub_status(row) in {"both", "en"}:
            # only fill if missing en
            if not (
                row.get("subtitle_en_rel")
                or "en" in langs
                or str(row.get("en_status") or "").lower() == "ready"
            ):
                row["subtitle_en_rel"] = hit["en_rel"]
                row["en_status"] = "ready"
                langs.add("en")
                rels.append(hit["en_rel"])
                changed = True
            elif hit.get("en_rel"):
                rels.append(hit["en_rel"])
        elif hit.get("en_rel"):
            # already has en in catalog — still push oss
            rels.append(hit["en_rel"])
            if not row.get("subtitle_en_rel"):
                row["subtitle_en_rel"] = hit["en_rel"]
                row["en_status"] = "ready"
                langs.add("en")
                changed = True
        if hit.get("zh_rel"):
            if not (
                row.get("subtitle_zh_rel")
                or "zh" in langs
                or str(row.get("zh_status") or "").lower() == "ready"
            ):
                row["subtitle_zh_rel"] = hit["zh_rel"]
                row["zh_status"] = "ready"
                langs.add("zh")
                rels.append(hit["zh_rel"])
                changed = True
            else:
                rels.append(hit["zh_rel"])
                if not row.get("subtitle_zh_rel"):
                    row["subtitle_zh_rel"] = hit["zh_rel"]
                    row["zh_status"] = "ready"
                    langs.add("zh")
                    changed = True
        if changed:
            row["subtitle_langs"] = sorted(langs)
            notes = str(row.get("notes") or "")
            if "media_salvage" not in notes:
                row["notes"] = (notes + " | media_salvage").strip(" |")
            updated += 1
    return updated, sorted(set(rels))


def run_softsub_fetch(host: str, rows: list[dict[str, Any]]) -> dict[str, int]:
    missing = [
        str(r.get("external_id") or "")
        for r in rows
        if softsub_status(r) == "missing" and str(r.get("external_id") or "").startswith("BV")
    ]
    if not missing:
        log("softsub fetch: nothing missing")
        return {"en": 0, "zh": 0, "n": 0}
    bvids_path = WORK / "missing_both_bvids.json"
    bvids_path.write_text(json.dumps(missing, indent=2) + "\n", encoding="utf-8")
    if not SOFTSUB_FETCH.is_file():
        raise SystemExit(f"missing {SOFTSUB_FETCH}")
    scp_to(host, bvids_path, "/tmp/missing_both_bvids.json")
    scp_to(host, SOFTSUB_FETCH, "/tmp/fetch_missing_softsubs_ecs.py")
    log(f"softsub fetch n={len(missing)}")
    proc = ssh(
        host,
        f"cd {REMOTE_API} && .venv/bin/python /tmp/fetch_missing_softsubs_ecs.py",
        timeout=1800,
    )
    print(proc.stdout[-2000:] if proc.stdout else "")
    if proc.returncode != 0:
        print(proc.stderr[-500:] if proc.stderr else "", file=sys.stderr)
    report_raw = ssh(host, "cat /tmp/missing_softsub_fetch.json || echo []").stdout
    report = json.loads(report_raw or "[]")
    return {
        "n": len(report),
        "en": sum(1 for x in report if x.get("en")),
        "zh": sum(1 for x in report if x.get("zh")),
    }


def run_translate_nohup(
    host: str,
    jobs: list[dict[str, Any]],
    *,
    force: bool,
    poll_s: int = 20,
    timeout_s: int = 6 * 3600,
) -> list[dict[str, Any]]:
    """Avoid SSH pipe stalls: nohup on ECS, poll result file."""
    if not jobs:
        return []
    WORK.mkdir(parents=True, exist_ok=True)
    jobs_path = WORK / "ds_jobs_live.json"
    jobs_path.write_text(json.dumps(jobs, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    scp_to(host, TRANSLATOR, "/tmp/ecs_deepseek_translate_srt.py")
    scp_to(host, jobs_path, "/tmp/ds_jobs_live.json")
    force_flag = " --force" if force else ""
    # clear previous result so poll doesn't exit early
    ssh(host, "rm -f /tmp/ae_ds_result_live.json /tmp/ae_ds_translate_live.log")
    start = (
        "nohup python3 /tmp/ecs_deepseek_translate_srt.py "
        "--jobs /tmp/ds_jobs_live.json "
        f"--media-root {REMOTE_MEDIA} "
        "--result /tmp/ae_ds_result_live.json "
        f"--batch 24{force_flag} "
        "> /tmp/ae_ds_translate_live.log 2>&1 & echo $!"
    )
    proc = ssh(host, start)
    pid = (proc.stdout or "").strip().splitlines()[-1].strip()
    log(f"DeepSeek nohup pid={pid} jobs={len(jobs)}")
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        check = ssh(
            host,
            "if test -f /tmp/ae_ds_result_live.json; then echo DONE; "
            "elif kill -0 %s 2>/dev/null; then echo RUN; "
            "else echo DEAD; fi" % pid,
        )
        state = (check.stdout or "").strip()
        if state == "DONE":
            break
        if state == "DEAD":
            # may have finished between checks
            exists = ssh(host, "test -f /tmp/ae_ds_result_live.json && echo YES || echo NO")
            if "YES" in (exists.stdout or ""):
                break
            tail = ssh(host, "tail -40 /tmp/ae_ds_translate_live.log || true").stdout
            raise RuntimeError(f"DeepSeek died without result\n{tail[-800:]}")
        # progress
        prog = ssh(
            host,
            "tail -1 /tmp/ae_ds_translate_live.log 2>/dev/null; "
            "python3 -c \"from pathlib import Path;import json;\n"
            "jobs=json.load(open('/tmp/ds_jobs_live.json'));media=Path('%s');\n"
            "done=sum(1 for j in jobs if (media/j['dst_rel']).is_file() and (media/j['dst_rel']).stat().st_size>0);\n"
            "print(f'dst_present={done}/{len(jobs)}')\""
            % REMOTE_MEDIA,
        )
        log(f"translate poll: {(prog.stdout or '').strip().replace(chr(10), ' | ')}")
        time.sleep(poll_s)
    else:
        raise RuntimeError("DeepSeek translate timed out")
    raw = ssh(host, "cat /tmp/ae_ds_result_live.json").stdout
    return json.loads(raw)


def run_skill_reanalyze(keep_ids: set[str]) -> int:
    ids = sorted(keep_ids)
    cmd = [
        sys.executable,
        str(REPO / "tools" / "video" / "run_skill_ingest.py"),
        "--reanalyze",
        "--prefer-short",
        "--write-catalog",
        "--ids",
        *ids,
    ]
    log(f"skill-analyze --reanalyze n={len(ids)} (no second confirm)")
    return subprocess.call(cmd)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--confirm", type=Path, default=CONFIRM)
    ap.add_argument("--ssh-host", default="acquireenglish-ts")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--skip-softsub", action="store_true")
    ap.add_argument("--skip-translate", action="store_true")
    ap.add_argument("--skip-oss", action="store_true")
    ap.add_argument("--skip-analyze", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--salvage-only", action="store_true", help="Only wire existing ECS media SRTs")
    args = ap.parse_args()

    keep_ids = load_keep_ids(args.confirm)
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = keep_rows(cat, keep_ids)
    before = inventory(rows)
    log(f"KEEP={len(rows)} softsub_before={before}")

    if args.dry_run:
        jobs = build_jobs(rows)
        print(json.dumps({"before": before, "translate_jobs": len(jobs)}, ensure_ascii=False))
        return 0

    # 0) Salvage any SRTs already on ECS media (prior DeepSeek / softsub)
    salvaged, salvage_rels = apply_media_files_to_catalog(cat, keep_ids, host=args.ssh_host)
    if salvaged:
        cat["generated_at"] = datetime.now(timezone.utc).isoformat()
        CATALOG.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        log(f"salvaged catalog rows={salvaged}")
        cat = json.loads(CATALOG.read_text(encoding="utf-8"))
        rows = keep_rows(cat, keep_ids)

    after_salvage = inventory(rows)
    log(f"softsub_after_salvage={after_salvage}")

    if args.salvage_only:
        if not args.skip_oss and salvage_rels:
            ok, fail = push_rels_on_ecs(args.ssh_host, salvage_rels)
            log(f"oss salvage push ok≈{ok} fail≈{fail}")
        scp_to(args.ssh_host, CATALOG, f"{REMOTE_API}/data/video_classified_catalog.json")
        print(json.dumps({"before": before, "after": after_salvage, "salvaged": salvaged}, ensure_ascii=False))
        return 0

    # 1) Softsub pull for still-missing
    soft_stats = {"n": 0, "en": 0, "zh": 0}
    if not args.skip_softsub:
        soft_stats = run_softsub_fetch(args.ssh_host, rows)
        log(f"softsub_fetch={soft_stats}")
        # re-salvage after fetch
        salvaged2, rels2 = apply_media_files_to_catalog(cat, keep_ids, host=args.ssh_host)
        salvage_rels = sorted(set(salvage_rels + rels2))
        if salvaged2:
            cat["generated_at"] = datetime.now(timezone.utc).isoformat()
            CATALOG.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            cat = json.loads(CATALOG.read_text(encoding="utf-8"))
            rows = keep_rows(cat, keep_ids)
            log(f"post-softsub catalog rows={salvaged2}")

    mid = inventory(rows)
    log(f"softsub_after_softsub={mid}")

    # 2) DeepSeek for one-sided
    results: list[dict[str, Any]] = []
    jobs = build_jobs(rows)
    if not args.skip_translate and jobs:
        scp_to(args.ssh_host, CATALOG, f"{REMOTE_API}/data/video_classified_catalog.json")
        results = run_translate_nohup(args.ssh_host, jobs, force=args.force)
        ok_n = sum(1 for r in results if r.get("ok"))
        fail_n = len(results) - ok_n
        log(f"translate ok={ok_n} fail={fail_n}")
        (WORK / "ds_result_live.json").write_text(
            json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        jobs_by_id = {str(j["id"]): j for j in jobs}
        # fold prior batch
        prior = ssh(args.ssh_host, "test -f /tmp/ae_ds_result.json && cat /tmp/ae_ds_result.json || echo []")
        try:
            prior_list = json.loads(prior.stdout or "[]")
            if isinstance(prior_list, list):
                results = prior_list + results
        except Exception:  # noqa: BLE001
            pass
        merged: dict[str, dict[str, Any]] = {}
        for r in results:
            iid = str(r.get("id") or "")
            if not iid:
                continue
            prev = merged.get(iid)
            if prev is None or (r.get("ok") and not prev.get("ok")):
                merged[iid] = r
            elif r.get("ok") and prev.get("ok") and not r.get("skipped"):
                merged[iid] = r
        results = list(merged.values())
        updated = apply_results_to_catalog(cat, results, jobs_by_id)
        if updated:
            cat["generated_at"] = datetime.now(timezone.utc).isoformat()
            summary = cat.get("summary") if isinstance(cat.get("summary"), dict) else {}
            summary["auto_pipeline_at"] = cat["generated_at"]
            summary["deepseek_backfill_updated"] = updated
            cat["summary"] = summary
            CATALOG.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            log(f"catalog deepseek updated={updated}")
        # collect rels
        for r in results:
            if r.get("ok") and r.get("dst_rel"):
                salvage_rels.append(str(r["dst_rel"]).lstrip("/"))

    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = keep_rows(cat, keep_ids)
    after = inventory(rows)
    log(f"softsub_after_translate={after}")

    # 3) OSS
    if not args.skip_oss:
        # also re-scan media for all KEEP en/zh rels present
        _, all_rels = apply_media_files_to_catalog(
            json.loads(CATALOG.read_text(encoding="utf-8")), keep_ids, host=args.ssh_host
        )
        rels = sorted(set(salvage_rels + all_rels))
        ok, fail = push_rels_on_ecs(args.ssh_host, rels)
        log(f"oss push ok≈{ok} fail≈{fail} rels={len(rels)}")

    scp_to(args.ssh_host, CATALOG, f"{REMOTE_API}/data/video_classified_catalog.json")

    # 4) skill reanalyze — no second human confirm
    if not args.skip_analyze:
        # only rows that now have EN
        cat = json.loads(CATALOG.read_text(encoding="utf-8"))
        en_ids = [
            str(r["id"])
            for r in keep_rows(cat, keep_ids)
            if softsub_status(r) in {"both", "en"}
        ]
        if en_ids:
            rc = run_skill_reanalyze(set(en_ids))
            log(f"skill-analyze exit={rc}")
        else:
            log("skill-analyze skipped: no EN yet")

    out = {
        "keep": len(rows),
        "softsub_before": before,
        "softsub_after": after,
        "softsub_fetch": soft_stats,
        "salvaged_rows": salvaged,
    }
    print(json.dumps(out, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
