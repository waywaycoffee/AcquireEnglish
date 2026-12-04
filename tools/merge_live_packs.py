"""把多个已上线 pack 合成一个 ``pack.live.json``，供 App 单文件加载。

用法：

    python3 merge_live_packs.py pack.tense.live.json pack.agreement.live.json \
      -o pack.grammar.live.json

只做三件事：拼 points / levels / items / units，校验 id 唯一，重算单元顺序。
rules 取第一个包的（各包规则目前一致）；不一致会直接报错，避免静默覆盖。
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("packs", nargs="+")
    ap.add_argument("-o", "--out", default="pack.grammar.live.json")
    args = ap.parse_args()

    merged = {
        "version": "1.0",
        "meta": {
            "pack_id": "AE-GRAMMAR-LIVE",
            "title": "语法闯关（已上线合集）",
            "edition": "tense + agreement",
            "author": "AcquireEnglish",
            "updated_at": "2026-12-04",
        },
        "rules": None,
        "units": [],
        "points": [],
        "levels": [],
        "items": [],
    }

    for path in args.packs:
        pack = json.loads(Path(path).read_text(encoding="utf-8"))
        if merged["rules"] is None:
            merged["rules"] = pack["rules"]
        elif pack["rules"] != merged["rules"]:
            raise SystemExit(f"{path} 的 rules 与首个包不一致，先统一规则再合并")

        merged["points"] += pack["points"]
        merged["levels"] += pack["levels"]
        merged["items"] += pack["items"]
        for unit in pack.get("units") or []:
            # 各包的标题里带「Unit 3」这类原始编号，合并后顺序会变，统一剥掉，
            # 由前端按 order 显示「单元 n / 总数」。
            title = re.sub(r"^Unit\s*\d+\s*", "", unit["title"]).strip()
            # 同一个单元可能由多个包共同填充（时态单元就是逐点补的），
            # 按 id 合并 point_ids，位置取首次出现的顺序。
            existing = next((u for u in merged["units"] if u["id"] == unit["id"]), None)
            if existing is not None:
                for pid in unit["point_ids"]:
                    if pid not in existing["point_ids"]:
                        existing["point_ids"].append(pid)
                continue
            merged["units"].append({
                **unit, "title": title, "order": len(merged["units"]) + 1,
                "point_ids": list(unit["point_ids"]),
            })

    for key in ("points", "levels", "items"):
        ids = [x["id"] for x in merged[key]]
        dup = {x for x in ids if ids.count(x) > 1}
        if dup:
            raise SystemExit(f"{key} 存在重复 id：{sorted(dup)}")

    # 关卡与题目的归属必须闭合
    point_ids = {p["id"] for p in merged["points"]}
    level_ids = {lv["id"] for lv in merged["levels"]}
    item_ids = {i["id"] for i in merged["items"]}
    for lv in merged["levels"]:
        assert lv["point_id"] in point_ids, lv["id"]
        assert set(lv["item_ids"]) <= item_ids, lv["id"]
    for p in merged["points"]:
        assert set(p["level_ids"]) <= level_ids, p["id"]
    for it in merged["items"]:
        assert it["point_id"] in point_ids, it["id"]

    Path(args.out).write_text(
        json.dumps(merged, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(
        f"written {args.out}: points={len(merged['points'])} "
        f"levels={len(merged['levels'])} items={len(merged['items'])}"
    )


if __name__ == "__main__":
    main()
