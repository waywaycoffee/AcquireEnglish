#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""批量收尾：仅处理「已满 8 章但成稿尚未新规则化」的部。

流程：补漏词 → 统一标注 → 清超纲/多余词 → 组装 → 全量验收。
不会重跑已固化的成稿，可反复执行。
"""
from __future__ import annotations
import io
import json
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
D = HERE / "_llm_work" / "agent_drafts"
T = HERE / "_llm_work" / "agent_tasks"
BOOKS = HERE / "books"
PY = sys.executable


def new_ok(f: str) -> bool:
    p = BOOKS / f
    return p.exists() and "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()


def main() -> None:
    targets = []
    for p in sorted(T.glob("*.json")):
        t = json.loads(p.read_text(encoding="utf-8"))
        f = t["file"]
        stem = f[:-3]
        if len(list(D.glob(stem + ".ch*.md"))) == 8 and not new_ok(f):
            targets.append(stem)
    print(f"待收尾 {len(targets)} 部")
    ok = fail = 0
    for stem in targets:
        subprocess.run([PY, str(HERE / "_llm_work" / "patch_missing.py"), stem + ".md"],
                       capture_output=True)
        subprocess.run([PY, str(HERE / "fix_marks_agent.py"), stem + ".md"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
        subprocess.run([PY, str(HERE / "trim_excess.py"), stem + ".md"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
        r = subprocess.run([PY, str(HERE / "agent_assemble.py"), stem + ".md"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        out = [x for x in (r.stdout or "").strip().splitlines() if x.strip()]
        last = out[-1] if out else ""
        if "FAIL" in last:
            fail += 1
            print("  FAIL", last)
        else:
            ok += 1
            print("  OK  ", last)
    print(f"收尾完成 {ok}，失败 {fail}")
    r = subprocess.run([PY, str(HERE / "verify.py"), "--skip-pending"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    print("===== 全量验收 =====")
    print((r.stdout or "").strip()[-600:])


if __name__ == "__main__":
    main()
