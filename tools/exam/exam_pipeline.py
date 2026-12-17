"""试卷生产线：百度网盘（OpenList 挂载）→ 发现新试卷 → 下载/OCR/拆卷 → 入题库 → 日报。

每天跑一次即可，幂等：同一份 PDF 只会处理一次，失败可重试，重试次数有上限。

链路完全复用后端已有实现，不重复造轮子：
    scan_folder     扫描目录、把 PDF 与配套音频配对
    import_papers   下载 → 文本提取 → 扫描件 OCR(Qwen-VL) → 原件传 OSS → DeepSeek 拆卷
    题库文件        拆出的题写到 media_cache/exam/.../bank/*.jsonl

本脚本负责后端没做的那一段：**增量水位、失败重试、题目去重、合并进题库、日报**。

用法（ECS 上，读 services/api/.env）：
    python tools/exam/exam_pipeline.py --config tools/exam/pipeline.json --dry-run
    python tools/exam/exam_pipeline.py --config tools/exam/pipeline.json
    python tools/exam/exam_pipeline.py --config ... --to-seed     # 同时合并进生产题库

配置字段见 pipeline.example.json。
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import re
import sqlite3
import sys
import time
from pathlib import Path
from typing import Any

ROOT_DEFAULT = Path("/opt/acquireenglish")
MAX_ATTEMPTS = 3


def load_env_file(path: Path) -> int:
    """把 services/api/.env 灌进 os.environ。

    后端是 systemd 用 EnvironmentFile 起的，所以 app.config 只读 os.environ；
    独立脚本不加载 .env 就会出现「缺少 DEEPSEEK_API_KEY」「OSS 未配置」这类假故障。
    """
    if not path.is_file():
        return 0
    loaded = 0
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, val = line.partition("=")
        key = key.strip()
        if not key or key in os.environ:
            continue
        os.environ[key] = val.strip().strip('"').strip("'")
        loaded += 1
    return loaded


# ------------------------------------------------------------------ 状态库
def open_state(path: Path) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.execute(
        """CREATE TABLE IF NOT EXISTS files (
            pdf_path TEXT PRIMARY KEY,
            exam_type TEXT,
            year TEXT,
            status TEXT,            -- ok / needs_ocr / error
            attempts INTEGER DEFAULT 0,
            questions INTEGER DEFAULT 0,
            questions_file TEXT,
            last_error TEXT,
            first_seen TEXT,
            updated_at TEXT
        )"""
    )
    db.execute("CREATE INDEX IF NOT EXISTS idx_status ON files(status)")
    db.commit()
    return db


def seen(db: sqlite3.Connection, pdf_path: str) -> dict[str, Any] | None:
    row = db.execute("SELECT status, attempts FROM files WHERE pdf_path=?", (pdf_path,)).fetchone()
    return {"status": row[0], "attempts": row[1]} if row else None


def mark(db: sqlite3.Connection, group: dict[str, Any], *, status: str, questions: int = 0,
         questions_file: str = "", error: str = "") -> None:
    now = time.strftime("%Y-%m-%d %H:%M:%S")
    db.execute(
        """INSERT INTO files (pdf_path, exam_type, year, status, attempts, questions, questions_file,
                              last_error, first_seen, updated_at)
           VALUES (?,?,?,?,1,?,?,?,?,?)
           ON CONFLICT(pdf_path) DO UPDATE SET
             status=excluded.status,
             attempts=files.attempts+1,
             questions=excluded.questions,
             questions_file=excluded.questions_file,
             last_error=excluded.last_error,
             updated_at=excluded.updated_at""",
        (group["pdf_path"], group.get("exam_type"), group.get("year"), status,
         questions, questions_file, error, now, now),
    )
    db.commit()


# ------------------------------------------------------------------ 题库合并
def stem_key(row: dict[str, Any]) -> str:
    body = f"{row.get('passage', '')}|{row.get('stem', '')}".lower()
    return hashlib.sha1(body.encode()).hexdigest()


def load_seed_keys(seed_path: Path) -> set[str]:
    keys: set[str] = set()
    if not seed_path.is_file():
        return keys
    for line in seed_path.read_text(encoding="utf-8").splitlines():
        try:
            keys.add(stem_key(json.loads(line)))
        except Exception:
            continue
    return keys


def merge_questions(questions_file: Path, seed_path: Path, *, exam_type: str, year: str,
                    paper_name: str, dry_run: bool) -> tuple[int, int, int]:
    """把拆出的题合并进题库：先过质量闸门，再题干级去重。

    返回 (新增, 重复跳过, 质量过滤)。闸门规则：写作题/无答案/选项不足两个的一律不入库，
    这些通常是讲义里的自评条目，不是客观题。
    """
    if not questions_file.is_file():
        return 0, 0, 0
    existing = load_seed_keys(seed_path)
    rows: list[dict[str, Any]] = []
    dup = 0
    filtered = 0
    top = 0
    if seed_path.is_file():
        for line in seed_path.read_text(encoding="utf-8").splitlines():
            try:
                top = max(top, int(json.loads(line).get("paper_id") or 0))
            except Exception:
                continue
    paper_id = top + 1
    for line in questions_file.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            q = json.loads(line)
        except Exception:
            continue
        if (q.get("q_type") or "").lower() == "writing" or not (q.get("answer") or "").strip() \
                or len(q.get("options") or []) < 2:
            filtered += 1
            continue
        key = stem_key(q)
        if key in existing:
            dup += 1
            continue
        existing.add(key)
        rows.append({
            "paper_id": paper_id,
            "section_no": q.get("section_no") or 1,
            "q_no": q.get("q_no") or len(rows) + 1,
            "q_type": q.get("q_type") or "single",
            "stem_group": q.get("stem_group") or "",
            "passage": q.get("passage") or "",
            "stem": q.get("stem") or "",
            "original_stem": q.get("original_stem") or "",
            "options": q.get("options") or [],
            "answer": q.get("answer") or "",
            "analysis": q.get("analysis") or "",
            "point_id": q.get("point_id") or "exam.unclassified",
            "sub_point": q.get("sub_point") or "",
            "cefr_level": q.get("cefr_level") or "",
            "difficulty": q.get("difficulty") or 2,
            "word_ids": q.get("word_ids") or [],
            "needs_review": bool(q.get("needs_review") or False),
            "copyright_status": "licensed_netdisk",
            "exam_tags": [exam_type] if exam_type else [],
            "paper_name": paper_name,
        })
    if dry_run or not rows:
        return len(rows), dup, filtered
    seed_path.parent.mkdir(parents=True, exist_ok=True)
    with seed_path.open("a", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
    return len(rows), dup, filtered


# ------------------------------------------------------------------ 主流程
async def run(args) -> int:
    root = Path(args.root).resolve()
    api_dir = root / "services/api"
    loaded = load_env_file(api_dir / ".env")
    print(f"已加载环境变量 {loaded} 项（{api_dir / '.env'}）", flush=True)
    for extra in (str(api_dir), str(root / "shared")):
        if extra not in sys.path:
            sys.path.insert(0, extra)

    from app.services.exam_ingest import import_papers, scan_folder  # noqa: PLC0415
    from app.services.openlist_client import OpenListClient  # noqa: PLC0415

    cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
    roots = cfg.get("roots") or []
    if not roots:
        print("配置里没有 roots，无事可做", file=sys.stderr)
        return 2
    limit = int(args.limit or cfg.get("daily_paper_limit") or 10)
    max_depth = int(cfg.get("max_depth") or 4)
    allow_ocr = bool(cfg.get("allow_ocr", True))
    decompose = bool(cfg.get("decompose", True))
    state_path = Path(args.state or cfg.get("state_db") or root / "tmp/exam_pipeline.sqlite")
    seed_path = Path(cfg.get("seed_file") or root / "shared/data/seeds/exam_questions.seed.jsonl")
    report_dir = Path(args.report_dir or cfg.get("report_dir") or root / "tmp/exam_reports")
    report_dir.mkdir(parents=True, exist_ok=True)

    db = open_state(state_path)
    client = OpenListClient()
    started = time.time()
    report: dict[str, Any] = {"started_at": time.strftime("%Y-%m-%d %H:%M:%S"),
                              "dry_run": bool(args.dry_run), "roots": [], "imported": [],
                              "totals": {"scanned": 0, "new": 0, "processed": 0,
                                         "ok": 0, "needs_ocr": 0, "error": 0,
                                         "questions_added": 0, "questions_dup": 0,
                                         "questions_filtered": 0}}

    for entry in roots:
        path = str(entry.get("path") or "").strip()
        if not path:
            continue
        depth = int(entry.get("max_depth") or max_depth)
        entries_cap = int(entry.get("max_entries") or cfg.get("max_entries") or 4000)
        try:
            groups = await scan_folder(client, path, max_depth=depth, max_entries=entries_cap)
        except Exception as exc:  # noqa: BLE001
            print(f"[扫描失败] {path}: {type(exc).__name__}: {exc}", flush=True)
            report["roots"].append({"path": path, "error": f"{type(exc).__name__}: {exc}"})
            continue

        name_filter = entry.get("name_filter") or cfg.get("name_filter") or ""
        pattern = re.compile(name_filter, re.IGNORECASE) if name_filter else None
        if pattern:
            before = len(groups)
            groups = [g for g in groups if pattern.search(g["pdf_name"])]
            print(f"[{path}] 名称过滤 {before} → {len(groups)}", flush=True)

        pending: list[dict[str, Any]] = []
        for group in groups:
            prev = seen(db, group["pdf_path"])
            if prev and prev["status"] == "ok":
                continue
            if prev and prev["attempts"] >= MAX_ATTEMPTS:
                continue
            pending.append(group)
        print(f"[{path}] 扫到 {len(groups)} 份 PDF，待处理 {len(pending)}", flush=True)
        report["totals"]["scanned"] += len(groups)
        report["totals"]["new"] += len(pending)
        report["roots"].append({"path": path, "scanned": len(groups), "pending": len(pending)})

        if args.dry_run or not pending:
            continue

        batch = pending[:limit]
        payload = await import_papers(
            client, batch,
            decompose=decompose,
            allow_ocr=allow_ocr,
            limit=len(batch),
            offset=0,
        )
        by_name = {g["pdf_name"]: g for g in batch}
        for item in payload.get("items", []):
            group = by_name.get(item.get("pdf_name") or "", {})
            status = item.get("status") or "error"
            qfile = item.get("questions_local") or ""
            added = dup = dropped = 0
            if qfile and args.to_seed:
                added, dup, dropped = merge_questions(
                    Path(qfile), seed_path,
                    exam_type=item.get("exam_type") or "",
                    year=item.get("year") or "",
                    paper_name=item.get("pdf_name") or "",
                    dry_run=False,
                )
            report["totals"]["questions_added"] += added
            report["totals"]["questions_dup"] += dup
            report["totals"]["questions_filtered"] += dropped
            report["totals"]["processed"] += 1
            report["totals"][status if status in ("ok", "needs_ocr", "error") else "error"] += 1
            report["imported"].append({
                "pdf": item.get("pdf_name"),
                "exam_type": item.get("exam_type"),
                "year": item.get("year"),
                "status": status,
                "ocr_used": item.get("ocr_used", False),
                "questions": item.get("questions", 0),
                "questions_added": added,
                "questions_dup": dup,
                "questions_filtered": dropped,
                "issues": item.get("issues", [])[:5],
            })
            if group:
                mark(db, group, status=status, questions=int(item.get("questions") or 0),
                     questions_file=qfile, error="; ".join(item.get("issues", [])[:3]))
            print(f"  {'ok ' if status == 'ok' else status:8} {item.get('pdf_name')} "
                  f"题 {item.get('questions', 0)}（入 {added}/重 {dup}/滤 {dropped}）", flush=True)

    report["elapsed_s"] = round(time.time() - started, 1)
    report["totals"]["seed_total"] = sum(1 for _ in seed_path.open()) if seed_path.is_file() else 0
    out = report_dir / f"pipeline-{time.strftime('%Y%m%d-%H%M%S')}.json"
    out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    t = report["totals"]
    print(f"\n合计：扫 {t['scanned']} 份，新 {t['new']}，处理 {t['processed']}"
          f"（ok {t['ok']} / 待OCR {t['needs_ocr']} / 失败 {t['error']}），"
          f"入库 {t['questions_added']} 题（重复跳过 {t['questions_dup']}，质量过滤 {t['questions_filtered']}），"
          f"题库现有 {t['seed_total']} 题，用时 {report['elapsed_s']}s")
    print(f"日报：{out}")
    return 0 if t["error"] == 0 else 1


def main() -> None:
    parser = argparse.ArgumentParser(description="百度网盘试卷生产线")
    parser.add_argument("--root", default=str(ROOT_DEFAULT))
    parser.add_argument("--config", default=str(ROOT_DEFAULT / "tools/exam/pipeline.json"))
    parser.add_argument("--state", default="")
    parser.add_argument("--report-dir", default="")
    parser.add_argument("--limit", type=int, default=0, help="本次最多处理几份（默认取配置）")
    parser.add_argument("--to-seed", action="store_true", help="把拆出的题合并进生产题库")
    parser.add_argument("--dry-run", action="store_true", help="只扫描并报告新增，不下载不处理")
    args = parser.parse_args()
    sys.exit(asyncio.run(run(args)))


if __name__ == "__main__":
    main()
