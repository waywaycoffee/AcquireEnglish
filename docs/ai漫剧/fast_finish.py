#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""单进程批量组装：补漏词 → 修嵌套标注 → 归一形态 → 清超纲 → 组装。

复用各脚本的函数，避免为每部启动 4 个子进程。可反复执行（只处理未成稿的部）。
"""
from __future__ import annotations
import contextlib
import io
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "_llm_work"))

from fix_marks_agent import fix as f_marks  # noqa: E402
from fix_nested import fix as f_nested  # noqa: E402
from trim_excess import trim  # noqa: E402
from agent_assemble import assemble  # noqa: E402
from patch_missing import patch  # noqa: E402

T = HERE / "_llm_work" / "agent_tasks"
D = HERE / "_llm_work" / "agent_drafts"
B = HERE / "books"
SINK = io.StringIO()


def new_ok(f: str) -> bool:
    p = B / f
    return p.exists() and "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()


def main() -> None:
    targets = []
    for p in sorted(T.glob("*.json")):
        t = json.loads(p.read_text(encoding="utf-8"))
        stem = p.stem
        if len(list(D.glob(stem + ".ch*.md"))) >= t["chapters"] and not new_ok(t["file"]):
            targets.append(stem)
    print(f"待组装 {len(targets)} 部", flush=True)
    ok = fail = 0
    for stem in targets:
        with contextlib.redirect_stdout(SINK):
            patch(stem)
            f_nested(stem)
            f_marks(stem)
            trim(stem)
            r = assemble(stem)
        if r["ok"]:
            ok += 1
        else:
            fail += 1
            print("  FAIL", r["file"], r["msg"], flush=True)
        if (ok + fail) % 50 == 0:
            print(f"  进度 {ok + fail}/{len(targets)}", flush=True)
    print(f"完成 {ok}，失败 {fail}", flush=True)


if __name__ == "__main__":
    main()
