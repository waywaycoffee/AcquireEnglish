#!/usr/bin/env python3
"""Agent-Reach 候选导入器（B 站，可选补充源）。

Agent-Reach（https://github.com/Panniantong/Agent-Reach，MIT）只是「候选发现」：
它不下载、不转码、不分类。实测（2026-12-19，20 条英文查询）它每词稳定返回
20 条、带回播放量，但过门禁的候选里混有直播回放 / OST / 翻弹 / 中文讲解，
且约 3.5% 的条目 bvid 为空。所以这里只把它当补充池：

1. 读取 `agent-reach bilibili search <kw> --limit 20` 的原始 JSON（每行一个，或
   把多个查询的收入同一个 JSON 数组，每条带 `category` / `keyword`）；
2. 用 `search_watch_categories._kind()` 同一套门禁过滤；
3. 产出与 `search_watch_categories.py --out` 相同 schema 的行，可直接合并进
   `--out` 文件（脚本启动时会读入已有行并一起去重 / 排名）。

用法：
  # 先在装了 Agent-Reach 的机器上收集（每行一个 JSON）
  for kw in ...; do agent-reach bilibili search "$kw" --limit 20; done > ar_raw.jsonl

  # 转成候选行（category 用 --default-category 或每行自己带 category 字段）
  python3 tools/video/agent_reach_candidates.py \
      --input ar_raw.jsonl --category 游戏 --out tools/video/out/ar_rows_游戏.json

  # 再把 --out 作为 --out 文件跑正式搜索，已有行会一起参与排名与去重
  python3 tools/video/search_watch_categories.py --used used.json --out tools/video/out/ar_rows_游戏.json
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import re
from pathlib import Path

_HTML = re.compile(r"<[^>]+>")


def _load_gate():
    spec = importlib.util.spec_from_file_location(
        "search_watch_categories", Path(__file__).with_name("search_watch_categories.py")
    )
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


def _duration_sec(raw: object) -> int:
    if raw is None:
        return 0
    if isinstance(raw, (int, float)):
        return int(raw)
    parts = [p for p in str(raw).strip().split(":") if p.strip().isdigit()]
    total = 0
    for part in parts:
        total = total * 60 + int(part)
    return total


def _play(raw: object) -> int:
    if isinstance(raw, str):
        text = raw.replace(",", "").strip()
        if text.endswith("万"):
            try:
                return int(float(text[:-1]) * 10000)
            except ValueError:
                return 0
        raw = text
    try:
        return int(raw or 0)
    except (TypeError, ValueError):
        return 0


def _clean(text: object) -> str:
    return _HTML.sub("", str(text or "")).strip()


def iter_payloads(text: str):
    """Accept a JSONL file or a single JSON array of payloads."""
    text = text.strip()
    if not text:
        return
    if text.startswith("["):
        for row in json.loads(text):
            if isinstance(row, dict):
                yield row
        return
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(row, dict):
            yield row


def rows_from_payload(payload: dict, *, category: str, gate) -> list[dict]:
    keyword = str(payload.get("keyword") or payload.get("query") or "")
    items = payload.get("items") or []
    rows: list[dict] = []
    for item in items:
        if not isinstance(item, dict):
            continue
        raw = item.get("raw") if isinstance(item.get("raw"), dict) else {}
        bvid = str(raw.get("bvid") or raw.get("id") or "").strip()
        if not bvid.startswith("BV"):
            continue  # Agent-Reach 偶发 bvid 为空，直接丢
        title = _clean(item.get("title") or raw.get("title"))
        author = _clean(item.get("author") or raw.get("author")) or "B站UP主"
        kind = gate._kind(category, title, author)
        if not kind:
            continue
        duration = _duration_sec(raw.get("duration"))
        if duration and (duration < 45 or duration > gate.MAX_DURATION):
            continue
        rows.append(
            {
                "category": category,
                "search_level": "agent-reach",
                "query": keyword,
                "bvid": bvid,
                "title": title,
                "author": author,
                "duration_sec": duration,
                "pages": 1,
                "play": _play(raw.get("play")),
                "like": 0,
                "pick": kind,
                "cover_url": None,
                "watch_url": f"https://www.bilibili.com/video/{bvid}",
                "level_status": "unconfirmed",
            }
        )
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True, help="agent-reach 输出 JSON/JSONL")
    parser.add_argument("--category", default="", help="默认分类（payload 里带 category 时优先）")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    gate = _load_gate()
    out_rows: list[dict] = []
    seen: set[str] = set()
    for payload in iter_payloads(args.input.read_text(encoding="utf-8")):
        category = str(payload.get("category") or args.category or "").strip()
        if category not in gate.CATEGORY_OK:
            continue
        for row in rows_from_payload(payload, category=category, gate=gate):
            if row["bvid"] in seen:
                continue
            seen.add(row["bvid"])
            out_rows.append(row)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(out_rows, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {len(out_rows)} -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())