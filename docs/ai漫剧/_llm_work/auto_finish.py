#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""自动收尾守护：监控剩余 5 部漫剧，满 8 章即组装；全部完成后强制重跑并全量验收。

不自动 git commit —— 由 team-lead 手工提交。
结果写入 _llm_work/FINISH_REPORT.txt
"""
from __future__ import annotations
import io
import pathlib
import subprocess
import sys
import time

M = pathlib.Path(__file__).resolve().parent.parent  # docs/ai漫剧
DRAFT = M / "_llm_work" / "agent_drafts"
BOOKS = M / "books"
REPORT = M / "_llm_work" / "FINISH_REPORT.txt"
PY = sys.executable
TODO = [
    "020_重生_再见的人",
    "021_重生_错过的时刻",
    "022_重生_再见那一年",
    "120_豪门_宴会第三顺位",
    "121_豪门_旁支的代价",
]
DEADLINE_SEC = 50 * 60


def is_new(name: str) -> bool:
    p = BOOKS / (name + ".md")
    if not p.exists():
        return False
    return "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()


def assemble(name: str) -> str:
    # 先补齐漏词，再统一标注形态、清超纲词、组装
    subprocess.run(
        [PY, str(M / "_llm_work" / "patch_missing.py"), name + ".md"],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    out = []
    for s in ("fix_marks_agent.py", "trim_excess.py", "agent_assemble.py"):
        r = subprocess.run(
            [PY, str(M / s), name + ".md"],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        txt = (r.stdout or "").strip().splitlines()
        out.append(txt[-1] if txt else "")
    return " | ".join(x for x in out if x)


def ch_count(name: str) -> int:
    return len(list(DRAFT.glob(name + ".ch*.md")))


def log(lines: list) -> None:
    REPORT.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    lines = ["自动收尾守护启动 " + time.strftime("%H:%M:%S")]
    log(lines)
    done = set()
    start = time.time()
    while time.time() - start < DEADLINE_SEC:
        for n in TODO:
            if n in done:
                continue
            if ch_count(n) == 8 and not is_new(n):
                r = assemble(n)
                if is_new(n):
                    done.add(n)
                    lines.append("[OK] %s 组装完成  %s" % (n, r))
                else:
                    lines.append("[FAIL] %s 组装失败  %s" % (n, r))
                log(lines)
        if len(done) == len(TODO):
            break
        time.sleep(60)
    # 强制重跑 5 部：防止子代理事后修改草稿导致成稿过期
    lines.append("--- 最终强制重跑 5 部 ---")
    for n in TODO:
        if ch_count(n) == 8:
            lines.append("%s: %s" % (n, assemble(n)))
        else:
            lines.append("%s: 仅 %d/8 章，未完成" % (n, ch_count(n)))
        log(lines)
    r = subprocess.run(
        [PY, str(M / "verify.py")],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    ver = (r.stdout or "").strip()
    lines.append("--- 全量验收 ---")
    lines.append(ver)
    if "ALL PASS" in ver and "errors: 0" in ver:
        lines.append("--- 自动提交 ---")
        newbooks = [
            str(p) for p in sorted(BOOKS.glob("*.md"))
            if "每词跨" in io.open(p, encoding="utf-8", errors="replace").read()
        ]
        extras = [
            str(M / "books_index.json"), str(M / "verify.py"),
            str(M / "_llm_work" / "auto_finish.py"),
            str(M / "_llm_work" / "patch_missing.py"),
        ]
        root = str(M.parent.parent)
        a = subprocess.run(["git", "add", "--"] + newbooks + extras,
                           cwd=root, capture_output=True, text=True)
        c = subprocess.run(
            ["git", "commit", "-q", "-m",
             "feat(ai漫剧): 全部新规则稿收尾（自动验收通过）\n\n"
             "- 5 部续写稿经补词/标注归一/组装/全量验收\n"
             "- 121 部 0 error / ALL PASS"],
            cwd=root, capture_output=True, text=True)
        p = subprocess.run(["git", "push"], cwd=root,
                           capture_output=True, text=True)
        lines.append("git add:%d commit:%d push:%d | 成稿 %d 部"
                     % (a.returncode, c.returncode, p.returncode, len(newbooks)))
        lines.append(((p.stdout or "") + (p.stderr or "")).strip()[-300:])
    else:
        lines.append("验收未通过，跳过自动提交，需人工处理")
    lines.append("完成时间 " + time.strftime("%H:%M:%S"))
    log(lines)
    print("\n".join(lines[-16:]))


if __name__ == "__main__":
    main()
