"""把 docs/ai漫剧/books/*.md 解析成 Format B 章节 JSON（供接口/导入使用）。

用法：python docs/ai漫剧/build_seed_json.py
输入：books_index.json（元信息）+ books/*.md（正文与全书词表）
输出：books_seed.json
"""

from __future__ import annotations

import json
import re
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).parent
BOOKS = HERE / "books"

CH_RE = re.compile(r"\n## 第(\d+)章\s*(.+?)\n")
ROW_RE = re.compile(r"^\| ([a-z][a-z' -]*) \| ([^|]*) \| 第(\d+)章 \| (\d+) \|$", re.M)
STRUCT_OVERRIDE = {"穿越": "全局埋底反转", "重生": "全局埋底反转", "悬疑": "多层连环反转"}


def parse_chapters(raw: str) -> list[dict]:
    marks = list(CH_RE.finditer(raw))
    out = []
    for i, m in enumerate(marks):
        num = int(m.group(1))
        start = m.end()
        end = marks[i + 1].start() if i + 1 < len(marks) else raw.find("\n---\n\n### 词表")
        if end < 0:
            end = len(raw)
        body = raw[start:end].strip()
        out.append({
            "chapter_num": num,
            "chapter_title": f"第{num}章 {m.group(2).strip()}",
            "content": body,
        })
    return out


def main() -> None:
    idx = json.load(open(HERE / "books_index.json", encoding="utf-8"))
    novels = []
    for meta in idx["novels"]:
        raw = (BOOKS / meta["file"]).read_text(encoding="utf-8")
        chapters = parse_chapters(raw)

        rows = ROW_RE.findall(raw)
        by_first = defaultdict(list)
        for w, zh, first, cnt in rows:
            by_first[int(first)].append({
                "word": w, "pos": "", "meaning": zh,
                "chapter_count": 1, "exposure_count": int(cnt),
            })
        for ch in chapters:
            ch["vocab_list"] = by_first.get(ch["chapter_num"], [])
            ch["genre"] = meta["genre"]
            ch["book_id"] = meta["book_id"]
            ch["plot_structure"] = STRUCT_OVERRIDE.get(meta["genre"], "常规连载")
            ch["density_tier"] = 2
            ch["gap_report"] = ""
            ch["source_md"] = meta["file"]
            tail = [x for x in re.split(r"[。？！]", ch["content"]) if x.strip()]
            ch["cliffhanger"] = tail[-1].strip()[:60] if tail else ""
            ch["story_synopsis"] = ""
            ch["highlight"] = ch["chapter_title"].split(" ", 1)[-1]

        for i, ch in enumerate(chapters[:-1]):
            ch["story_synopsis"] = chapters[i + 1]["chapter_title"]

        novels.append({
            "file": meta["file"],
            "genre": meta["genre"],
            "book_id": meta["book_id"],
            "book": meta["book_title"],
            "novel_title": meta["novel_title"],
            "structure": STRUCT_OVERRIDE.get(meta["genre"], "常规连载"),
            "chapters": chapters,
        })

    out = HERE / "books_seed.json"
    out.write_text(json.dumps({"novels": novels}, ensure_ascii=False, indent=1), encoding="utf-8")
    ch_total = sum(len(n["chapters"]) for n in novels)
    rows_total = sum(len(c["vocab_list"]) for n in novels for c in n["chapters"])
    print(f"novels={len(novels)} chapters={ch_total} vocab_rows={rows_total} -> {out.name}")


if __name__ == "__main__":
    main()
