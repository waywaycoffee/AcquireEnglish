"""把 docs/ai漫剧/*.md 解析成 Format B 章节 JSON（供接口/导入使用）。

用法：python docs/ai漫剧/build_seed_json.py
输出：docs/ai漫剧/seed_chapters.json
"""

from __future__ import annotations

import json
import re
from pathlib import Path

HERE = Path(__file__).parent

# 文件前缀 -> 题材 / 词书 / 结构
MANIFEST: dict[str, dict[str, str]] = {
    "01": {"genre": "末世", "book_id": "gaokao_core", "book": "高考核心（4,208 词）", "structure": "常规连载"},
    "02": {"genre": "穿越", "book_id": "word_atlas", "book": "爱快情景插画词书（7,298 词）", "structure": "全局埋底反转"},
    "03": {"genre": "都市", "book_id": "highfreq_2000", "book": "常用 2000 词（1,764 词）", "structure": "常规连载"},
    "04": {"genre": "职场", "book_id": "chunks_conversational_1000", "book": "口语常用语块 1000（1,018 条）", "structure": "常规连载"},
    "05": {"genre": "校园", "book_id": "curriculum_k12", "book": "义务教育课标适配（3,055 词）", "structure": "常规连载"},
    "06": {"genre": "商战", "book_id": "lilinji_190655d4fb16db9f", "book": "BEC 词汇乱序版（3,633 词）", "structure": "常规连载"},
    "07": {"genre": "修仙", "book_id": "lilinji_5e1a2323de65ffc9", "book": "新概念英语第四册（新版）（784 词）", "structure": "常规连载"},
    "08": {"genre": "逆袭", "book_id": "junior_high_core", "book": "初中核心（1,929 词）", "structure": "常规连载"},
    "09": {"genre": "重生", "book_id": "fce_core", "book": "剑桥 FCE 适配（2,954 词）", "structure": "全局埋底反转"},
    "10": {"genre": "悬疑", "book_id": "lilinji_97ac867933839f29", "book": "2016 雅思词汇胜经（6,803 词）", "structure": "多层连环反转"},
    "11": {"genre": "豪门", "book_id": "highfreq_3000", "book": "常用 3000 词（2,617 词）", "structure": "常规连载"},
}

CH_RE = re.compile(r"\n## 第(\d+)章\s*(.+?)\n")
ROW_RE = re.compile(r"\|\s*([A-Za-z' \-]+?)\s*\|\s*([a-z]+\.|phr\.)\s*\|\s*(.+?)\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|")


def parse(path: Path) -> dict:
    raw = path.read_text(encoding="utf-8")
    key = path.name[:2]
    meta = MANIFEST[key]

    chapters: list[dict] = []
    marks = list(CH_RE.finditer(raw))
    for idx, m in enumerate(marks):
        num = int(m.group(1))
        title = m.group(2).strip()
        start = m.end()
        end = marks[idx + 1].start() if idx + 1 < len(marks) else len(raw)
        block = raw[start:end]
        block = block.split("\n---")[0]

        hl = re.search(r"<!--\s*highlight:\s*(.+?)\s*-->", block)
        content = re.sub(r"<!--.*?-->", "", block).strip()

        chapters.append(
            {
                "genre": meta["genre"],
                "book_id": meta["book_id"],
                "book": meta["book"],
                "plot_structure": meta["structure"],
                "density_tier": 1,
                "chapter_num": num,
                "chapter_title": f"第{num}章 {title}",
                "highlight": hl.group(1) if hl else "",
                "content": content,
            }
        )

    # 词表 + 悬念/梗概
    tabs = re.split(r"\*\*第(\d+)章\*\*", raw)
    for i in range(1, len(tabs), 2):
        num = int(tabs[i])
        vocab = [
            {"word": w, "pos": pos, "meaning": mean, "chapter_count": int(cc), "exposure_count": int(ec)}
            for w, pos, mean, cc, ec in ROW_RE.findall(tabs[i + 1])
        ]
        for ch in chapters:
            if ch["chapter_num"] == num:
                ch["vocab_list"] = vocab

    cliff = re.search(r"\*\*悬念断点\*\*：(.+?)\n", raw)
    nxt = re.search(r"\*\*下章梗概\*\*：(.+?)\n", raw)
    for ch in chapters:
        ch["cliffhanger"] = cliff.group(1).strip() if cliff else ""
        ch["story_synopsis"] = nxt.group(1).strip() if nxt else ""
        ch.setdefault("vocab_list", [])
        ch["gap_report"] = ""
        ch["source_md"] = path.name
    return {"file": path.name, **{k: v for k, v in meta.items()}, "chapters": chapters}


def main() -> None:
    files = sorted(p for p in HERE.glob("*.md") if p.name[:2] in MANIFEST)
    novels = [parse(p) for p in files]
    out = HERE / "seed_chapters.json"
    out.write_text(json.dumps({"novels": novels}, ensure_ascii=False, indent=2), encoding="utf-8")

    total_ch = sum(len(n["chapters"]) for n in novels)
    total_word = sum(len(c["vocab_list"]) for n in novels for c in n["chapters"])
    print(f"novels={len(novels)} chapters={total_ch} vocab_rows={total_word} -> {out.name}")


if __name__ == "__main__":
    main()
