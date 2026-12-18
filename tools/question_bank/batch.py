"""Batch entry gate for the Cambridge question bank (KET / PET / FCE).

Batch 拆题、入库、发布 may only start after all 47 Part-type standard specimens
pass independent acceptance (``specimens.py``).  This module is the single
batch entry point; every batch path must call :func:`require_gate` first and
gets :class:`BatchBlocked` when the gate is not fully green.

The actual ingestion (authorized netdisk -> dedup -> OCR/parse -> OSS read
back -> App verification) needs the ECS / OpenList / OSS environment and is
intentionally not executed by this local module; ``run_batch`` only opens the
gate and returns the stage plan so a later authorised run can continue from
it.
"""

from __future__ import annotations

import argparse
import json
import shutil
from pathlib import Path

from . import specimens, spec

STAGES = ("discover", "dedup", "fetch", "ocr_parse", "review", "ingest",
          "oss_publish", "oss_read_back", "app_verify")


class BatchBlocked(RuntimeError):
    """Raised when batch processing is attempted before 47/47 pass."""


def require_gate(report: dict) -> None:
    """Raise ``BatchBlocked`` unless every one of the 47 types passed."""
    total = report.get("total")
    passed = report.get("passed")
    failed = report.get("failed", 0)
    blocked = report.get("blocked", 0)
    if total != spec.TOTAL_PARTS:
        raise BatchBlocked(
            f"specimen gate has {total} entries, expected {spec.TOTAL_PARTS}")
    if passed != spec.TOTAL_PARTS or failed or blocked:
        bad = [
            f"{s['id']}={s['status']}"
            for s in report.get("specimens", [])
            if s.get("status") != specimens.PASSED
        ]
        raise BatchBlocked(
            f"specimen gate {passed}/{total} passed, {failed} failed, "
            f"{blocked} blocked; batch refused ({', '.join(bad[:8])})")


def run_batch(*, samples_dir: Path | str | None = None,
              fixture: Path | str | None = None,
              report: dict | None = None,
              out_dir: Path | str | None = None,
              execute: bool = False,
              processor=None) -> dict:
    """Check the 47/47 gate then either return the plan or call processor."""
    if report is None:
        report = specimens.accept_all(samples_dir, fixture=fixture)
    if out_dir is not None:
        specimens.write_report(report, out_dir)
    require_gate(report)
    plan = {
        "levels": ["ket", "pet", "fce"],
        "stages": list(STAGES),
        "specimens_passed": report["passed"],
        "specimens_total": report["total"],
    }
    if not execute:
        return {"gate": "open", "executed": False, "plan": plan}
    if processor is None:
        raise RuntimeError(
            "batch execution requires the authorised ECS/OpenList/OSS "
            "environment; pass a processor from that environment")
    return {"gate": "open", "executed": True,
            "result": processor(plan)}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--samples", type=Path, default=specimens.DEFAULT_SAMPLES)
    parser.add_argument("--fixture", type=Path, default=specimens.FIXTURE)
    parser.add_argument("--report", type=Path,
                        help="reuse an existing specimens_report.json")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--inventory", type=Path,
                        help="OpenList inventory snapshot for the batch run")
    parser.add_argument("--work-dir", type=Path,
                        help="working cache / pipeline ledger directory")
    parser.add_argument("--db", type=Path,
                        help="local SQLite question bank path (default under work dir)")
    parser.add_argument("--root", default="",
                        help="OpenList mount root used by the batch client")
    parser.add_argument("--limit", type=int,
                        help="process at most N new sets in this invocation")
    parser.add_argument("--ocr-cache", type=Path,
                        help="offline OCR cache directory for scanned PDFs")
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args(argv)
    report = None
    if args.report:
        report = json.loads(args.report.read_text(encoding="utf-8"))

    processor = None
    report_obj = report
    if args.execute:
        from . import batch_processor

        work_dir = args.work_dir or Path(".tmp/cambridge/batch")
        work_dir.mkdir(parents=True, exist_ok=True)
        client = None
        storage = None
        try:  # optional OpenList client when the authorized API env is present
            from app.services import openlist_client, oss_storage
            if args.root:
                client = openlist_client.OpenListClient()
            if args.inventory is None:
                storage = oss_storage
        except Exception:
            pass
        if args.inventory and not (work_dir / "inventory.json").exists():
            shutil.copy2(args.inventory, work_dir / "inventory.json")
        proc = batch_processor.PipelineProcessor(
            work_dir, samples_dir=args.samples,
            inventory_path=args.inventory or (work_dir / "inventory.json"),
            db_path=args.db, root=args.root, client=client, storage=storage,
            ocr_cache_dir=args.ocr_cache)
        processor = lambda plan: proc.run(  # noqa: E731
            report_obj, execute=True, limit=args.limit)

    try:
        if processor is not None:
            if report_obj is None:
                report_obj = specimens.accept_all(
                    args.samples, fixture=args.fixture)
            result = run_batch(samples_dir=args.samples, fixture=args.fixture,
                               report=report_obj, out_dir=args.out,
                               execute=True, processor=processor)
        else:
            result = run_batch(samples_dir=args.samples, fixture=args.fixture,
                               report=report, out_dir=args.out,
                               execute=args.execute, processor=None)
    except BatchBlocked as exc:
        print(f"BLOCKED: {exc}")
        return 1
    plan = result.get("plan") or {"specimens_passed": report_obj.get("passed"),
                                  "specimens_total": report_obj.get("total")}
    print(f"gate open: specimens {plan['specimens_passed']}/"
          f"{plan['specimens_total']}; executed={result['executed']}")
    if result.get("executed") and result.get("result"):
        out = result["result"]
        if out.get("totals"):
            print(json.dumps(out["totals"], ensure_ascii=False))
        if out.get("db_stats"):
            print(json.dumps(out["db_stats"], ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())