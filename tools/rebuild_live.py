"""按固定顺序重建 pack.live.json。

以前的 live 是一路 append 合并出来的，顺序取决于合并先后，容易漂。
这里把「已上线的单点包」按学习顺序写死，任何时点都能一条命令重放出同样的 live。

用法（在仓库根）：

    python3 tools/rebuild_live.py            # 默认写 apps/mobile/... 与 services/api/... 两处
    python3 tools/rebuild_live.py --out xxx.json

注意：`pack.tense.json` 是早期 8 点骨架（5 个未来时态为空），**不参与**重建；
它的 3 个有内容的点（一般现在/一般过去/现在完成）已由单点包替换。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGETS = [
    ROOT / "apps/mobile/assets/data/grammar/grammar_level",
    ROOT / "services/api/data/grammar_level",
]

# 学习顺序 = 单元顺序 + 单元内点的顺序
ORDER = [
    "basic_sentence",
    # 2 动词时态（8 点）
    "pres_simple", "pres_progressive", "past_simple", "future_simple",
    "past_progressive", "pres_perfect", "past_perfect", "perf_progressive",
    "agreement", "article", "infinitive", "gerund", "participle",
    "noun_clause", "relative_clause", "adverbial_clause", "mood",
    "adjective", "adverb", "preposition", "coordinate_clause",
    "clause_reduction_general", "adjective_clause_reduction",
    "noun_clause_reduction", "adverbial_clause_reduction", "inversion",
]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="")
    args = ap.parse_args()

    base = TARGETS[0]
    packs = []
    for name in ORDER:
        p = base / f"pack.{name}.json"
        if not p.exists():
            raise SystemExit(f"缺少单点包：{p}")
        packs.append(str(p))

    outs = [Path(args.out)] if args.out else [t / "pack.live.json" for t in TARGETS]
    for out in outs:
        subprocess.run(
            [sys.executable, str(ROOT / "tools/merge_live_packs.py"), *packs, "-o", str(out)],
            check=True,
        )
        data = json.loads(out.read_text(encoding="utf-8"))
        # 单元标题里的「Unit n」已在合并时剥掉；这里只做一次完整性断言，
        # 防止以后再加包时出现空关卡或空点。
        empty = [p["id"] for p in data["points"] if not p["level_ids"]]
        if empty:
            raise SystemExit(f"存在没有关卡的点：{empty}")
        for unit in data["units"]:
            unit["order"] = data["units"].index(unit) + 1
        out.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"[ok] {out.relative_to(ROOT)}: "
              f"units={len(data['units'])} points={len(data['points'])} "
              f"levels={len(data['levels'])} items={len(data['items'])}")


if __name__ == "__main__":
    main()
