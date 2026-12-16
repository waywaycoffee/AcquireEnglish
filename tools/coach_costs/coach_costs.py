"""Generate an offline tutor cost report, or reconcile actual settled amounts."""
from __future__ import annotations

import argparse
import csv
import os
import sys
from datetime import date
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "shared"))
from digital_human_usage import SCALE, _tag, ledger, ledger_path, period, read_period


def reconcile(path, stream, *, replace=False):
    """Only confirmed, dedicated tutor spend. One total per day/provider/model."""
    entries = {}
    table = csv.DictReader(stream)
    if table.fieldnames != ["day", "provider", "model", "paid_cny"]:
        raise ValueError("请使用日实扣模板，仅含 day,provider,model,paid_cny 四列")
    for line, row in enumerate(table, 2):
        try:
            day = date.fromisoformat(row["day"].strip()).isoformat()
            vendor = _tag(row["provider"])
            model = _tag(row["model"])
            raw = row["paid_cny"].strip()
            if len(raw) > 32 or not raw.lstrip("-").replace(".", "", 1).isdigit():
                raise ValueError
            amount = Decimal(raw)
            if (None in row or "unknown" in (vendor, model) or not amount.is_finite() or
                    abs(amount) >= 10**9 or amount.as_tuple().exponent < -9):
                raise ValueError
            key = (day, vendor, model)
            if key in entries:
                raise ValueError
            entries[key] = int(amount * SCALE)
        except (AttributeError, KeyError, ValueError, ArithmeticError) as exc:
            raise ValueError(f"第 {line} 行无效或存在重复日汇总，请检查账单模板") from exc
    if not entries:
        raise ValueError("没有账单行")
    with ledger(path) as db:
        db.execute("BEGIN IMMEDIATE")
        for key, amount in entries.items():
            old = db.execute("SELECT paid_nano FROM bills WHERE day=? AND provider=? AND model=?", key).fetchone()
            if old and old[0] != amount and not replace:
                raise ValueError("已有不同的实扣金额。核对后可使用 --replace 修正")
            db.execute("INSERT OR REPLACE INTO bills VALUES (?,?,?,?)", (*key, amount))
    return len(entries)


def main():
    parser = argparse.ArgumentParser(description="数字人用量和账单核对，日期按北京时间")
    parser.add_argument("--db", type=Path, default=ledger_path())
    parser.add_argument("--bills", type=Path, help="已核对的日实扣汇总 CSV")
    parser.add_argument("--replace", action="store_true", help="允许修正已导入的日汇总")
    parser.add_argument("--out", type=Path, default=Path("coach-costs.html"))
    span = parser.add_mutually_exclusive_group()
    span.add_argument("--days", type=int, default=30)
    span.add_argument("--day", help="YYYY-MM-DD")
    args = parser.parse_args()
    if args.days < 1 or args.days > 3660:
        parser.error("--days 应在 1 到 3660 之间")
    if args.out.suffix.lower() != ".html" or args.out.resolve() in {p.resolve() for p in (args.db, args.bills) if p}:
        parser.error("输出必须为独立的 .html 文件")
    try:
        start, end = period(args.days, args.day)
        if args.bills:
            with args.bills.open(encoding="utf-8-sig", newline="") as file:
                print(f"已核对 {reconcile(args.db, file, replace=args.replace)} 条日账单")
    except ValueError as exc:
        parser.error(str(exc))
    from report import render_html
    rows, bills = read_period(start, end, path=args.db)
    html = render_html(rows, bills)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with os.fdopen(os.open(args.out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as fp:
        fp.write(html)
    print(f"{start} 至 {end} 共 {len(rows)} 次调用，{len(bills)} 条实扣汇总。{args.out.resolve()}")


if __name__ == "__main__":
    main()
