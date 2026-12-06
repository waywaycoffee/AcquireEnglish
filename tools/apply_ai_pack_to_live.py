"""把 AI 补充关（``*-AI``）并进线上合集包 ``pack.live.json``。

方案 A 的 ``normalize_grammar_items.py`` 产出的仍是「单点包」形状：基线五关
原样 + 末尾一关 AI 补充题。直接用它覆盖 live 会把整个点重复一遍，所以单独
提供这个工具，只做增量：

1. 取 AI 包里 id 以 ``-AI`` 结尾的关卡及其题目；
2. 写到 live 包对应 point 的 ``level_ids`` 末尾（order 重排到最后）；
3. 基线五关的顺序、题量、讲解卡一律不动；
4. 写之前查重：同 id 关卡/题已存在则拒绝，避免重复追加。

用法::

    python3 tools/apply_ai_pack_to_live.py /tmp/ai_pd.json \\
        -o services/api/data/grammar_level/pack.live.json

写完请把同一个文件同步到 ``apps/mobile/assets/data/grammar/grammar_level/``，
再跑 ``tools/validate_grammar_pack.py ... --strict``。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("ai_pack")
    ap.add_argument("-o", "--out", required=True)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    ai = json.loads(Path(args.ai_pack).read_text(encoding="utf-8"))
    live = json.loads(Path(args.out).read_text(encoding="utf-8"))

    ai_levels = [lv for lv in ai["levels"] if lv["id"].endswith("-AI")]
    if not ai_levels:
        raise SystemExit(f"{args.ai_pack} 里没有 *-AI 关卡，先用 normalize 生成")
    if len(ai_levels) > 1:
        raise SystemExit("AI 包里出现多个 *-AI 关卡，先确认只追加一关")

    level = ai_levels[0]
    point_id = level["point_id"]
    items = [it for it in ai["items"] if it["id"] in level["item_ids"]]
    if not items:
        raise SystemExit("AI 关卡没有题目，拒绝合入")

    live_point = next((p for p in live["points"] if p["id"] == point_id), None)
    if live_point is None:
        raise SystemExit(f"live 包里没有语法点 {point_id}")

    if any(lv["id"] == level["id"] for lv in live["levels"]):
        raise SystemExit(f"关卡 {level['id']} 已在 live 里，先移除旧版本再合入")
    dup = {it["id"] for it in items} & {it["id"] for it in live["items"]}
    if dup:
        raise SystemExit(f"题目 id 冲突：{sorted(dup)[:5]}")

    point_levels = [lv for lv in live["levels"] if lv["point_id"] == point_id]
    level["order"] = max(lv["order"] for lv in point_levels) + 1
    level["point_id"] = point_id

    live["levels"].append(level)
    live["items"].extend(items)
    if level["id"] not in live_point["level_ids"]:
        live_point["level_ids"].append(level["id"])

    print(f"[OK] {point_id} 追加 {level['id']}：{len(items)} 题，"
          f"该点关卡 {len(live_point['level_ids'])} 关，总题量 {len(live['items'])}")
    if args.dry_run:
        print("[dry-run] 未写文件")
        return
    Path(args.out).write_text(
        json.dumps(live, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"[write] {args.out}")


if __name__ == "__main__":
    main()
