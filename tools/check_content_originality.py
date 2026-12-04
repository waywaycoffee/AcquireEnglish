"""内容原创性检查：确认题目/讲解卡没有照搬 grammar-club 原文。

背景：语法目录（22 章结构）可以借，正文和例句不能抄。教研用 LLM 生成时最容易
"顺手复制"教材例句，肉眼很难逐条比对，所以固化成 CI 检查：

    python3 check_content_originality.py \
      --pack ../../pack.tense.live.json \
      --source-dir /path/to/grammar_club/chapters \
      --report originality.md

判定口径：
- 英文按 5-gram 词序列比对，中文按 8-gram 字符比对；
- 单个字段有 >= threshold（默认 18%）的 n-gram 出现在原文里就算"疑似复制"；
- 另报最长连续重合片段，便于人工快速判断是术语撞车还是整句照抄。
术语、语法名称这类短片段不计入（候选文本少于 40 字符直接跳过）。
"""
from __future__ import annotations

import argparse
import json
import re
from collections import Counter
from pathlib import Path
from typing import Any, Iterable

WORD_RE = re.compile(r"[A-Za-z']+")
CJK_RE = re.compile(r"[\u4e00-\u9fff]")


def load_source_texts(source_dir: Path) -> list[str]:
    out: list[str] = []
    for path in sorted(source_dir.rglob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            continue
        out.extend(_strings(data))
    return out


def _strings(node: Any) -> Iterable[str]:
    if isinstance(node, str):
        if len(node) >= 30:
            yield node
    elif isinstance(node, dict):
        for k, v in node.items():
            if k in ("id", "titleZh", "chapter"):
                continue
            yield from _strings(v)
    elif isinstance(node, list):
        for v in node:
            yield from _strings(v)


def en_ngrams(text: str, n: int = 5) -> set[tuple[str, ...]]:
    words = [w.lower() for w in WORD_RE.findall(text)]
    return {tuple(words[i:i + n]) for i in range(len(words) - n + 1)}


def zh_ngrams(text: str, n: int = 8) -> set[str]:
    chars = CJK_RE.findall(text)
    return {"".join(chars[i:i + n]) for i in range(len(chars) - n + 1)}


def build_index(sources: list[str]) -> tuple[set, set]:
    en: set[tuple[str, ...]] = set()
    zh: set[str] = set()
    for s in sources:
        en |= en_ngrams(s)
        zh |= zh_ngrams(s)
    return en, zh


def candidate_texts(pack: dict) -> list[tuple[str, str, str]]:
    """返回 (定位, 字段, 文本)。"""
    out: list[tuple[str, str, str]] = []
    for p in pack.get("points", []):
        out.append((p["id"], "summary", p.get("summary", "")))
        for i, card in enumerate(p.get("teach_cards") or []):
            out.append((p["id"], f"teach[{i}].body", card.get("body_md", "")))
            for j, ex in enumerate(card.get("examples") or []):
                out.append((p["id"], f"teach[{i}].ex{j}", f"{ex.get('en','')} {ex.get('zh','')}"))
            out.append((p["id"], f"teach[{i}].pitfall", card.get("pitfall") or ""))
    for it in pack.get("items", []):
        out.append((it["id"], "stem", it.get("stem", "")))
        out.append((it["id"], "explanation", it.get("explanation") or ""))
        payload = it.get("payload", {})
        for key in ("sentence", "template", "source", "zh"):
            if isinstance(payload.get(key), str):
                out.append((it["id"], f"payload.{key}", payload[key]))
        for k, ans in enumerate(payload.get("answers") or []):
            text = " ".join(ans) if isinstance(ans, list) else str(ans)
            out.append((it["id"], f"answers[{k}]", text))
        for t in payload.get("tokens") or []:
            pass  # 单个词块不比对
    return [(a, b, c) for a, b, c in out if len(c.strip()) >= 40]


def longest_shared(text: str, sources: list[str], n: int = 5) -> str:
    """只在同一篇源文本内找最长连续共现，跨文档拼接不算。"""
    best = ""
    tw = [w.lower() for w in WORD_RE.findall(text)]
    if len(tw) < n:
        return ""
    grams = {tuple(tw[i:i + n]) for i in range(len(tw) - n + 1)}
    for src in sources:
        sw = [w.lower() for w in WORD_RE.findall(src)]
        runs: list[str] = []
        i = 0
        while i <= len(sw) - n:
            if tuple(sw[i:i + n]) in grams:
                j = i + n
                while j < len(sw) and tuple(sw[j - n + 1:j + 1]) in grams:
                    j += 1
                runs.append(" ".join(sw[i:j]))
                i = j
            else:
                i += 1
        if runs and len(max(runs, key=len).split()) > len(best.split()):
            best = max(runs, key=len)
    return best


def check_pack(pack: dict, sources: list[str], en_idx: set, zh_idx: set,
               threshold: float) -> list[dict]:
    rows = []
    for loc, field, text in candidate_texts(pack):
        eg = en_ngrams(text)
        zg = zh_ngrams(text)
        hits_en = eg & en_idx
        hits_zh = zg & zh_idx
        total = len(eg) + len(zg)
        if total == 0:
            continue
        ratio = (len(hits_en) + len(hits_zh)) / total
        if ratio < 0.05:
            continue
        shared = longest_shared(text, sources)
        rows.append({
            "loc": loc, "field": field, "ratio": round(ratio, 3),
            "en_hits": len(hits_en), "zh_hits": len(hits_zh),
            "shared": shared, "text": text[:160],
            "verdict": "copied" if ratio >= threshold else "check",
        })
    return sorted(rows, key=lambda r: -r["ratio"])


def to_markdown(rows: list[dict], threshold: float) -> str:
    lines = [f"# 内容原创性报告（阈值 {threshold:.0%}）", ""]
    if not rows:
        return "\n".join(lines + ["没有发现重合片段。"])
    for r in rows[:30]:
        lines.append(f"- **{r['verdict']}** `{r['loc']}` · {r['field']} · 重合 {r['ratio']:.0%}")
        if r["shared"]:
            lines.append(f"  - 最长重合：`{r['shared'][:120]}`")
        lines.append(f"  - 原文：{r['text'].replace(chr(10), ' ')}")
    return "\n".join(lines)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pack", nargs="+", required=True)
    ap.add_argument("--source-dir", required=True)
    ap.add_argument("--threshold", type=float, default=0.18)
    ap.add_argument("--report", default="")
    args = ap.parse_args()

    sources = load_source_texts(Path(args.source_dir))
    if not sources:
        raise SystemExit("源目录里没有可用文本")
    en_idx, zh_idx = build_index(sources)

    failed = 0
    all_rows: list[dict] = []
    for pack_path in args.pack:
        pack = json.loads(Path(pack_path).read_text(encoding="utf-8"))
        rows = check_pack(pack, sources, en_idx, zh_idx, args.threshold)
        all_rows += rows
        copied = [r for r in rows if r["verdict"] == "copied"]
        failed += len(copied)
        print(f"{Path(pack_path).name}: 可疑 {len(rows)} 条，超阈值 {len(copied)} 条")
        for r in rows[:8]:
            print(f"  {r['verdict']:6} {r['ratio']:5.1%} {r['loc']:18} {r['field']:12} {r['shared'][:60]}")

    if args.report:
        Path(args.report).write_text(to_markdown(all_rows, args.threshold), encoding="utf-8")
        print(f"报告：{args.report}")

    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
