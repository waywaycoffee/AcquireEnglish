"""把老的 0–1 mastery 迁移成星级，历史进度不丢。

老数据形态（grammar_mastery_store.dart）：
    key = "grammar_mastery_v1"
    value = {"grammar-tense": 0.8, "grammar-clause": 0.3, ...}   // 22 个知识点 id

新体系按 level 记 best_stars。映射策略（刻意保守）：
    m < 0.6            → 不动（对应原来"未点亮"）
    0.6 ≤ m < 0.8      → 该点 drill/apply 各 1 星，boss 不打星
    0.8 ≤ m < 1.0      → drill/apply 各 2 星，boss 不打星
    m ≥ 1.0            → drill/apply 各 3 星，boss 仍不打星
boss 一律不给星：老数据只证明"练过"，不能证明"综合关通过"。这样点状态最多到 passed，
学生真要 master 必须自己打一次 boss，避免老用户一夜全图点亮。

用法：
    # 1) 干跑，看会写多少关
    python3 migrate_mastery_to_stars.py --input mastery.json --pack ../pack.tense.pilot.json

    # 2) 落到服务端 SQLite（先备份 progress.db）
    python3 migrate_mastery_to_stars.py --input mastery.json --pack ../pack.tense.pilot.json \
        --apply-db ../integration/backend/data/grammar_level/progress.db --user-id 42

    # 3) 从 Android 的 shared_prefs xml 直接读
    python3 migrate_mastery_to_stars.py --prefs-xml ~/shared_prefs/FlutterSharedPreferences.xml ...

输入 JSON 的 value 也可能是 {"grammar-tense": {"mastery": 0.8}}，两种都兼容。
"""
from __future__ import annotations

import argparse
import html
import json
import re
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path


def load_mastery(args) -> dict[str, float]:
    if args.prefs_xml:
        text = Path(args.prefs_xml).read_text(encoding="utf-8", errors="ignore")
        # Flutter 会把 key 前缀成 flutter.，值里的引号被 xml 转义
        m = re.search(r'name="flutter\.grammar_mastery_v1"[^>]*>(.*?)</string>', text, re.S)
        if not m:
            m = re.search(r'name="grammar_mastery_v1"[^>]*>(.*?)</string>', text, re.S)
        if not m:
            raise SystemExit("在 xml 里没找到 grammar_mastery_v1")
        raw = json.loads(html.unescape(m.group(1)))
    else:
        raw = json.loads(Path(args.input).read_text(encoding="utf-8") or "{}")

    out: dict[str, float] = {}
    for k, v in raw.items():
        if isinstance(v, dict):
            v = v.get("mastery", v.get("value", 0))
        try:
            out[str(k)] = float(v)
        except (TypeError, ValueError):
            continue
    return out


def stars_for(mastery: float) -> int:
    if mastery >= 1.0:
        return 3
    if mastery >= 0.8:
        return 2
    if mastery >= 0.6:
        return 1
    return 0


def plan(pack: dict, mastery: dict[str, float]) -> dict[str, dict]:
    """返回 {level_id: {best_stars, reason}}，只包含非讲解关。"""
    levels = {lv["id"]: lv for lv in pack["levels"]}
    out: dict[str, dict] = {}
    matched: list[str] = []
    for point in pack["points"]:
        legacy = point.get("legacy_id") or point.get("code") or point["id"]
        m = mastery.get(legacy)
        if m is None:
            # 兼容老 id 直接就是 point id 的情况
            m = mastery.get(point["id"])
        if m is None:
            continue
        stars = stars_for(m)
        if stars == 0:
            continue
        if legacy not in matched:
            matched.append(legacy)
        for lid in point["level_ids"]:
            lv = levels[lid]
            if lv["kind"] == "teach":
                continue
            if lv["kind"] == "boss":
                continue  # 见模块注释：boss 必须真打
            if not lv["item_ids"]:
                continue  # 题位未填的关卡不发星，避免"有星没法练"
            out[lid] = {"best_stars": stars, "reason": f"{legacy}={m:.2f}"}
    if matched:
        print("命中老知识点：" + "，".join(f"{k}={mastery[k]:.2f}" for k in matched))
    return out


def apply_db(db: str | Path, user_id: str, planned: dict[str, dict]) -> None:
    conn = sqlite3.connect(db, timeout=8)
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    try:
        with conn:
            for lid, info in planned.items():
                conn.execute(
                    """INSERT INTO level_progress(user_id, level_id, best_stars, attempts, viewed, attempted, updated_at)
                       VALUES(?,?,?,0,0,0,?)
                       ON CONFLICT(user_id, level_id) DO UPDATE SET
                         best_stars=MAX(level_progress.best_stars, excluded.best_stars),
                         updated_at=excluded.updated_at""",
                    (user_id, lid, info["best_stars"], now),
                )
    finally:
        conn.close()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", help="mastery JSON 文件")
    ap.add_argument("--prefs-xml", help="Android shared_prefs xml")
    ap.add_argument("--pack", required=True)
    ap.add_argument("--apply-db", help="目标 SQLite；不给则只干跑")
    ap.add_argument("--user-id", default="anon")
    ap.add_argument("--out", help="把计划写成 JSON，便于 review 后再执行")
    args = ap.parse_args()
    if not args.input and not args.prefs_xml:
        raise SystemExit("需要 --input 或 --prefs-xml")

    pack = json.loads(Path(args.pack).read_text(encoding="utf-8"))
    mastery = load_mastery(args)
    planned = plan(pack, mastery)

    total_stars = sum(v["best_stars"] for v in planned.values())
    print(f"将写入 {len(planned)} 个关卡，共 {total_stars} 星")
    for lid, info in sorted(planned.items()):
        print(f"  {lid}: {info['best_stars']}★  ({info['reason']})")

    if args.out:
        Path(args.out).write_text(json.dumps(planned, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"计划已写入 {args.out}")

    if args.apply_db:
        apply_db(args.apply_db, args.user_id, planned)
        print(f"已写入 {args.apply_db}（user_id={args.user_id}）")


if __name__ == "__main__":
    sys.exit(main())
