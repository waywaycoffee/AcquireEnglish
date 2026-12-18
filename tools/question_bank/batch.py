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
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args(argv)
    report = None
    if args.report:
        report = json.loads(args.report.read_text(encoding="utf-8"))
    try:
        result = run_batch(samples_dir=args.samples, fixture=args.fixture,
                           report=report, out_dir=args.out,
                           execute=args.execute)
    except BatchBlocked as exc:
        print(f"BLOCKED: {exc}")
        return 1
    print(f"gate open: specimens {result['plan']['specimens_passed']}/"
          f"{result['plan']['specimens_total']}; executed="
          f"{result['executed']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())