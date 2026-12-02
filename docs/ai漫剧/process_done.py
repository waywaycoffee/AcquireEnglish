#!/usr/bin/env python3
"""只处理已写满 8 章的书：统一标注 → 清多余词 → 组装。

避免碰正在写的书（只写了部分章）。
"""
from __future__ import annotations
import pathlib, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
DRAFT = HERE / "_llm_work" / "agent_drafts"


def complete() -> list[str]:
    stems = {f.name.split(".ch")[0] for f in DRAFT.glob("*.ch*.md")}
    return sorted(s for s in stems if len(list(DRAFT.glob(s + ".ch*.md"))) == 8)


def main() -> None:
    stems = complete()
    print(f"已写满 8 章: {len(stems)} 部")
    py = sys.executable
    fails = []
    for s in stems:
        subprocess.run([py, str(HERE / "fix_marks_agent.py"), s + ".md"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
        subprocess.run([py, str(HERE / "trim_excess.py"), s + ".md"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
        r = subprocess.run([py, str(HERE / "agent_assemble.py"), s + ".md"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        out = (r.stdout or "").strip()
        if "FAIL" in out:
            fails.append(out)
    print(f"组装完成 {len(stems)}，失败 {len(fails)}")
    for f in fails:
        print(" ", f)


if __name__ == "__main__":
    main()
