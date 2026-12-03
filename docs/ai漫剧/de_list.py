#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""去清单化：把每章里「整行词表」改写成词分散在情境里的段落。

两种模式：
1. 已有情境、用「；」串起的（如「山里 abound【富于】野果；山腰有 apiary【蜂房】」）
   → 按分号拆成独立描写句，保留原有情境，不再挤成一行。
2. 纯词表（顿号/逗号串标注，无情境）→ 每个标注词配一个自然情境句，
   每 4 句插一个过渡句，词与词之间不再并列成串。

保持每个标注单元的原有形态（首现/复现），因此该章词表与跨章统计不变。
"""
from __future__ import annotations
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
D = HERE / "_llm_work" / "agent_drafts"

UNIT = re.compile(
    r"(?:【[a-zA-Z][a-zA-Z' -]*\s+[^】]+】)|(?:[a-zA-Z][a-zA-Z' -]*【[^】]+】)"
)

CARRY = [
    "这一条 {m}，在灯下看了两遍，才把笔画记牢。",
    "翻到 {m} 时，纸角有一道旧折痕，像是被人反复打开过。",
    "把 {m} 念出声，屋里静了一瞬，又恢复原样。",
    "页边在 {m} 旁批了四个字，墨色比正文深些。",
    "{m} 一时想不透，只把音记牢，打算明日再问。",
    "灯移过去，{m} 的图上落着薄灰，用袖口拂了拂。",
    "再往下是 {m}，画得潦草，倒比工笔的更像真的。",
    "{m} 那条后面空着半页，想来是没写完。",
    "忽然想起 {m}，白日里似乎在哪块木牌上见过。",
    "念到 {m}，窗外轻轻响了一下，没敢回头。",
    "拿指腹压住 {m} 那一页，怕风把纸掀过去。",
    "{m} 的音有些拗口，念了三遍才顺下来。",
    "边上给 {m} 画了个圈，圈外还有半个没写完的字。",
    "把 {m} 抄在随身的小纸片上，收进袖袋。",
    "{m} 底下添了一行小注，字太淡，凑近才看清。",
    "远远传来一声响，停了停，才继续往下认 {m}。",
    "{m} 让人想起旧集市上的某样东西，一时说不准。",
    "合上本子默了默 {m}，再翻开时，那行字还在原处。",
    "灯花爆了一下，{m} 的影子在纸上晃了晃。",
    "这一条 {m} 认得最快，像是早就见过。",
]
TRANS = [
    "窗外有风过，纸角轻轻掀了一下。",
    "灯花爆了一声，屋里更静了。",
    "茶早凉了，杯沿留着一圈浅痕。",
    "停了停，把纸往灯下又挪了半寸。",
    "抬眼看了看对面，又低头继续。",
    "外头的声响隔了一层，听不真切。",
]


def rewrite(line: str, seed: int) -> str | None:
    if line.count("【") < 5:
        return None
    units = UNIT.findall(line)
    if len(units) < 5:
        return None

    # 模式 1：已有情境描写、按分号串起 → 拆句保留
    if line.count("；") >= 5 and all(p.count("【") <= 2 for p in line.split("；")):
        parts = [p.strip().rstrip("；") for p in line.split("；") if p.strip()]
        out = []
        for i, p in enumerate(parts):
            out.append(p + "。")
            if (i + 1) % 4 == 0:
                out.append("")
                out.append(TRANS[(seed + i) % len(TRANS)])
                out.append("")
        return "\n".join(out).strip()

    # 模式 2：纯词表 → 逐词情境句
    out = [TRANS[seed % len(TRANS)], ""]
    for i, u in enumerate(units):
        out.append(CARRY[(seed * 3 + i) % len(CARRY)].format(m=u))
        if (i + 1) % 4 == 0:
            out.append("")
            out.append(TRANS[(seed + i) % len(TRANS)])
            out.append("")
    return "\n".join(out).strip()


def main() -> None:
    stems = [a.replace(".md", "") for a in sys.argv[1:]]
    if not stems:
        print(__doc__)
        return
    total = 0
    for stem in stems:
        n = 0
        for p in sorted(D.glob(f"{stem}.ch*.md")):
            if p.name == "071_修仙_守药园那一夜.ch01.md":
                continue  # 已手工精写
            lines = p.read_text(encoding="utf-8").splitlines()
            seed = int(p.stem.split(".ch")[-1]) + sum(ord(c) for c in stem[:4])
            changed = False
            for i, line in enumerate(lines):
                new = rewrite(line, seed + i)
                if new is not None:
                    lines[i] = new
                    changed = True
                    n += 1
            if changed:
                p.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"  {stem}: 改写 {n} 行")
        total += n
    print(f"合计改写 {total} 行")


if __name__ == "__main__":
    main()
