"""Acceptance report for the Cambridge question bank.

Two gates, reported separately:

* structural - every set of every level is internally consistent and matches
  the catalog shape. Audited from the candidate definitions
  (``tools.cambridge.papers``) or from published index JSON.
* proofread - every one of the 47 Parts has a passing record in
  ``items.py``, checked against the original PDF and answer table.

Batch import and release may only start once both gates pass.
"""

from __future__ import annotations

import argparse
import json
from dataclasses import asdict
from datetime import datetime
from pathlib import Path

from . import catalog_audit, items, pipeline, spec, validate


def candidate_index(level_id: str) -> dict:
    """Shape of the index that ``tools.cambridge.papers`` would publish."""
    from tools.cambridge import papers as legacy

    level_spec = spec.level(level_id)
    sets = []
    for code in level_spec.codes():
        parsed_level, name, rows = legacy.definition(code)
        if parsed_level != level_id:
            raise ValueError(f"{code}: definition reports {parsed_level!r}")
        if len(rows) != len(level_spec.papers):
            raise ValueError(f"{code}: {len(rows)} papers")
        paper_rows = []
        for paper_spec, row in zip(level_spec.papers, rows):
            if len(row) != len(paper_spec.parts):
                raise ValueError(f"{code}: paper {paper_spec.index} has "
                                 f"{len(row)} parts")
            sections = []
            for part_spec, (pages_spec, mode, keys) in zip(paper_spec.parts, row):
                if isinstance(keys, str):
                    # Choice keys arrive as one letter per question, gap keys as
                    # a single accepted answer.
                    keys = list(keys) if mode > 0 else [keys]
                sections.append({
                    "pages": legacy.pages(pages_spec),
                    "mode": mode,
                    "keys": list(keys),
                })
            paper_rows.append({
                "minutes": {"ket": [60, 30, 10],
                            "pet": [45, 45, 30, 12],
                            "fce": [75, 80, 40, 14]}[level_id][
                                paper_spec.index - 1],
                "audio": [],
                "script": [],
                "sections": sections,
            })
        sets.append({"id": code, "name": name, "papers": paper_rows})
    return {"level": level_id, "schema": 1, "sets": sets}


def load_index(path: Path, level_id: str) -> dict:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if data.get("level") != level_id:
        raise ValueError(f"{path}: level {data.get('level')!r}")
    return data


def _result_payload(result: validate.Result) -> dict:
    return {
        "sets": result.sets,
        "parts_total": result.parts_total,
        "parts_ok": result.parts_ok,
        "objective_questions": result.objective_questions,
        "errors": [asdict(i) for i in result.errors],
        "warnings": [asdict(i) for i in result.warnings],
    }


def audit(levels: list[str], *, index_dir: Path | None = None,
          records_dir: Path | None = None,
          pipeline_path: Path | None = None,
          expect_sets: int | None = None) -> dict:
    records = items.load_records(records_dir) if records_dir else {}
    ledger = pipeline.load(pipeline_path) if pipeline_path else []
    catalog_problems = catalog_audit.differences()
    report = {
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "pipeline": pipeline.summarize(ledger),
        "spec": {
            "total_parts": spec.TOTAL_PARTS,
            "levels": {
                level_id: {
                    "sets": level.set_count,
                    "parts": level.part_count,
                    "objective_questions_per_set": level.objective_questions,
                }
                for level_id, level in spec.LEVELS.items()
            },
        },
        "catalog": {"ok": not catalog_problems,
                    "problems": catalog_problems},
        "levels": {},
    }
    structural_ok = not catalog_problems
    proofread_ok = True
    total_parts = total_ok = total_proof = 0
    records_total = records_passed = 0
    for level_id in levels:
        level_spec = spec.level(level_id)
        if index_dir:
            path = Path(index_dir) / f"{level_id}.json"
            data = load_index(path, level_id)
            result = validate.validate_index(level_id, data, mode="published",
                                             expect_sets=expect_sets)
            source = {"kind": "published", "path": str(path)}
        else:
            data = candidate_index(level_id)
            result = validate.validate_index(level_id, data, mode="candidate",
                                             expect_sets=expect_sets)
            source = {"kind": "candidate", "path": "tools.cambridge.papers"}
        coverage = items.coverage(level_id, records)
        structural_ok = structural_ok and result.passed
        proofread_ok = proofread_ok and coverage.complete
        total_parts += coverage.parts
        total_ok += result.parts_ok
        total_proof += coverage.types_passed
        records_total += coverage.records_total
        records_passed += coverage.passed
        report["levels"][level_id] = {
            "source": source,
            "structural": _result_payload(result),
            "proofread": asdict(coverage),
            "structural_gate": result.passed,
            "proofread_gate": coverage.complete,
        }
    report["gate"] = {
        "structural": structural_ok and total_ok == total_parts,
        "proofread": proofread_ok and total_proof == total_parts,
        "parts_total": total_parts,
        "parts_structurally_ok": total_ok,
        "parts_proofread": total_proof,
        "records_total": records_total,
        "records_proofread": records_passed,
    }
    report["gate"]["releasable"] = (report["gate"]["structural"]
                                    and report["gate"]["proofread"])
    return report


def _markdown(report: dict) -> str:
    gate = report["gate"]
    lines = [
        "# 剑桥题库验收报告",
        "",
        f"生成时间：{report['generated_at']}",
        f"结构核对：{gate['parts_structurally_ok']}/{gate['parts_total']} Part",
        f"逐项校对：{gate['parts_proofread']}/{gate['parts_total']} Part 类型"
        f"（记录 {gate['records_proofread']}/{gate['records_total']} 份）",
        f"可发布：{'是' if gate['releasable'] else '否'}",
        "",
        "## 分级",
        "",
        "| 级别 | 套数 | 结构通过 | 校对通过(类型) | 校对通过(记录) | 客观题/套 |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for level_id, block in report["levels"].items():
        spec_block = report["spec"]["levels"][level_id]
        structural = block["structural"]
        proof = block["proofread"]
        lines.append(
            f"| {level_id.upper()} | {len(structural['sets'])}/"
            f"{spec_block['sets']} | {structural['parts_ok']}/"
            f"{structural['parts_total']} | {proof['types_passed']}/"
            f"{proof['parts']} | {proof['passed']}/"
            f"{proof['records_total']} | "
            f"{spec_block['objective_questions_per_set']} |")
    stage_labels = {
        pipeline.DISCOVERED: "发现文件",
        pipeline.PARSED: "已解析",
        pipeline.DEDUPED: "去重",
        pipeline.MISSING: "缺失",
        pipeline.INGESTED: "入库",
        pipeline.PUBLISHED: "发布",
        pipeline.ACCESSIBLE: "可访问",
    }
    lines += ["", "## 流水线计数", "",
              "| 阶段 | 数量 |", "| --- | --- |"]
    for stage in pipeline.STAGES:
        lines.append(f"| {stage_labels[stage]} | "
                     f"{report['pipeline']['total'][stage]} |")
    lines += ["", "## 问题", ""]
    any_problem = False
    for level_id, block in report["levels"].items():
        for issue in block["structural"]["errors"]:
            any_problem = True
            lines.append(f"- **错误** {level_id}: {issue['where']} "
                         f"{issue['code']} - {issue['message']}")
        for issue in block["structural"]["warnings"]:
            any_problem = True
            lines.append(f"- 警告 {level_id}: {issue['where']} "
                         f"{issue['code']} - {issue['message']}")
        for problem in block["proofread"]["invalid"]:
            any_problem = True
            lines.append(f"- 校对记录无效 {level_id}: {problem}")
    if report["catalog"]["problems"]:
        any_problem = True
        for problem in report["catalog"]["problems"]:
            lines.append(f"- 目录不一致: {problem}")
    if not any_problem:
        lines.append("- 无")
    lines += ["", "## 距离发布还差", ""]
    remaining = gate["parts_total"] - gate["parts_proofread"]
    if gate["releasable"]:
        lines.append("- 两个门槛都已通过。")
    else:
        lines.append(f"- {remaining} 个 Part 缺少通过的逐项校对记录"
                     "（source、页码、区域、答案变体、音轨区间、主观题要求）。")
    return "\n".join(lines) + "\n"


def write(report: dict, out_dir: Path) -> tuple[Path, Path]:
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    json_path = out_dir / "report.json"
    md_path = out_dir / "report.md"
    json_path.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8")
    md_path.write_text(_markdown(report), encoding="utf-8")
    return json_path, md_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--levels", nargs="+", default=["ket", "pet", "fce"],
                        choices=["ket", "pet", "fce"])
    parser.add_argument("--index-dir", type=Path,
                        help="audit published <level>.json instead of the "
                             "candidate definitions")
    parser.add_argument("--records", type=Path,
                        help="folder of per-part proofreading records")
    parser.add_argument("--pipeline", type=Path,
                        help="pipeline ledger JSON (discovered/parsed/... "
                             "counts); missing defaults to an empty ledger")
    parser.add_argument("--out", type=Path, default=Path(".tmp/cambridge/acceptance"),
                        help="where report.json / report.md go")
    parser.add_argument("--expect-sets", type=int,
                        help="relax the expected set count (partial publish)")
    parser.add_argument("--init-records", type=Path,
                        help="write pending skeletons for every set/part and exit")
    args = parser.parse_args(argv)

    if args.init_records:
        written = 0
        for level_id in args.levels:
            written += items.write_skeletons(args.init_records, level_id)
        print(f"wrote {written} pending records to {args.init_records}")
        return 0

    report = audit(args.levels, index_dir=args.index_dir,
                   records_dir=args.records, pipeline_path=args.pipeline,
                   expect_sets=args.expect_sets)
    json_path, md_path = write(report, args.out)
    gate = report["gate"]
    print(f"structural {gate['parts_structurally_ok']}/{gate['parts_total']} parts, "
          f"proofread {gate['parts_proofread']}/{gate['parts_total']} parts, "
          f"releasable={'yes' if gate['releasable'] else 'no'}")
    print(f"report: {json_path}")
    return 0 if gate["releasable"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
