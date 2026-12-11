#!/usr/bin/env python3
"""Map book-to-skill extraction (or plain text / SRT) → AcquireEnglish drafts.

Modes:
  companion  — 数字人伴读教案草稿 JSON（chunks + discussion placeholders）
  reading    — 阅读文章草稿 JSON（段落；无音频，媒体仍走 OSS）
  corpus     — corpus_sentences 候选 JSONL（bind_object 待填）。
               并入 seeds 之后跑 tools/companion/build_lemma_packs.py，
               伴读稿只从这些语料句生成。
  word_clips — 转调 tools/word_clips/srt_to_seeds.py（需要 --srt）

Upstream skill: .agents/skills/book-to-skill/
Playbook: docs/skills/BOOK_TO_SKILL_COMPANION.md

Examples:
  python tools/reading/book_to_skill_to_seeds.py \\
    --workdir /tmp/book_skill_work-1234 \\
    --mode companion --title "Oz" --cefr A2 \\
    -o /tmp/oz_companion_plan.json

  python tools/reading/book_to_skill_to_seeds.py \\
    --text /tmp/book_skill_work-1234/full_text.txt \\
    --mode corpus --cefr A2 -o /tmp/candidates.jsonl

  python tools/reading/book_to_skill_to_seeds.py \\
    --mode word_clips --srt book.en.srt \\
    --video-id audiobook_01 \\
    --video-url misc/word_clips/samples/aesop_01.mp4 \\
    -o media/word_clips/audiobook_seeds.jsonl
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_WORD_CLIPS = _REPO / "tools" / "word_clips"
if str(_WORD_CLIPS) not in sys.path:
    sys.path.insert(0, str(_WORD_CLIPS))

_SOURCE_RE = re.compile(
    r"^={10,}\s*\nSOURCE:\s*(?P<name>.+?)\s*\(Path:\s*(?P<path>.+?)\)\s*\n={10,}\s*$",
    re.M,
)
_CHAPTER_RE = re.compile(
    r"^(?:Chapter|CHAPTER|Part|PART)\s+([0-9IVXLC]+)\b[^\n]*$",
    re.M,
)
_SENT_RE = re.compile(r"(?<=[.!?])\s+(?=[A-Z\"'])")
_WORD_RE = re.compile(r"[A-Za-z']+")


def _load_text_from_workdir(workdir: Path) -> tuple[str, dict]:
    text_path = workdir / "full_text.txt"
    meta_path = workdir / "metadata.json"
    if not text_path.is_file():
        raise SystemExit(f"missing full_text.txt in {workdir}")
    meta: dict = {}
    if meta_path.is_file():
        try:
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            meta = {}
    return text_path.read_text(encoding="utf-8"), meta


def strip_source_headers(raw: str) -> str:
    """Drop book-to-skill SOURCE banners; keep body text."""
    if not _SOURCE_RE.search(raw):
        return raw
    parts = _SOURCE_RE.split(raw)
    # split groups: preamble, name, path, body, name, path, body, ...
    bodies: list[str] = []
    if parts and parts[0].strip():
        bodies.append(parts[0].strip())
    i = 1
    while i + 2 < len(parts):
        body = parts[i + 2].strip()
        if body:
            bodies.append(body)
        i += 3
    return "\n\n".join(bodies).strip()


def split_chapters(text: str) -> list[tuple[str, str]]:
    """Return [(heading, body), ...]. Single untitled section if no chapters."""
    matches = list(_CHAPTER_RE.finditer(text))
    if not matches:
        body = text.strip()
        return [("full", body)] if body else []
    chapters: list[tuple[str, str]] = []
    # leading preamble before first chapter
    if matches[0].start() > 0:
        pre = text[: matches[0].start()].strip()
        if pre and len(_WORD_RE.findall(pre)) >= 20:
            chapters.append(("preamble", pre))
    for idx, m in enumerate(matches):
        start = m.start()
        end = matches[idx + 1].start() if idx + 1 < len(matches) else len(text)
        block = text[start:end].strip()
        heading = m.group(0).strip()
        body = block[len(heading) :].strip()
        chapters.append((heading, body or block))
    return chapters


def sentences_from(text: str, *, min_words: int, max_words: int) -> list[str]:
    # Drop chapter/part headings so they are not glued into the next sentence.
    lines = []
    for ln in text.splitlines():
        if _CHAPTER_RE.match(ln.strip()):
            continue
        lines.append(ln)
    cleaned = re.sub(r"\s+", " ", "\n".join(lines)).strip()
    if not cleaned:
        return []
    parts = _SENT_RE.split(cleaned) if re.search(r"[.!?]", cleaned) else [cleaned]
    out: list[str] = []
    for p in parts:
        s = p.strip(" \t\"'")
        if not s:
            continue
        n = len(_WORD_RE.findall(s))
        if n < min_words or n > max_words:
            continue
        out.append(s)
    return out


def chunk_sentences(sents: list[str], size: int = 5) -> list[dict]:
    chunks: list[dict] = []
    for i in range(0, len(sents), size):
        block = sents[i : i + size]
        # Recommend first sentence of the block for follow-read (reviewer can change).
        follow = [0] if block else []
        chunks.append(
            {
                "index": len(chunks),
                "sentences": block,
                "follow_read": follow,
            }
        )
    return chunks


def build_companion(
    text: str,
    *,
    title: str,
    cefr: str,
    audience: str,
    meta: dict,
) -> dict:
    chapters = split_chapters(strip_source_headers(text))
    sections: list[dict] = []
    for heading, body in chapters:
        sents = sentences_from(body, min_words=3, max_words=28)
        if not sents:
            continue
        sections.append(
            {
                "heading": heading,
                "chunks": chunk_sentences(sents, size=5),
            }
        )
    return {
        "schema": "acquireenglish.companion_plan.v1",
        "title": title,
        "cefr": cefr,
        "audience": audience,
        "read_mode_support": "both",
        "source_meta": {
            "words": meta.get("words") or meta.get("total_words"),
            "sources": [
                s.get("filename")
                for s in (meta.get("sources") or [])
                if isinstance(s, dict)
            ],
        },
        "sections": sections,
        "discussion_questions": [
            {
                "tier": "fact",
                "en": "",
                "zh_hint": "读完后：事实题（谁/什么/哪里）— AI 审核通过后写入",
            },
            {
                "tier": "opinion",
                "en": "",
                "zh_hint": "读完后：观点题 — AI 审核通过后写入",
            },
            {
                "tier": "transfer",
                "en": "",
                "zh_hint": "读完后：迁移题（生活联系）— AI 审核通过后写入",
            },
        ],
        "teach_script_outline": [
            "开场一句回顾本篇",
            "示范 1～2 句跟读",
            "收尾鼓励开口（不计语法分）",
        ],
        "notes": [
            "Shared-layer draft only; do not stream per-sentence LLM analysis in-app.",
            "Fill discussion_questions after reading finishes (PRD: no mid-read quiz).",
            "Audio/illustrations → OSS reading namespace; never APK assets.",
        ],
    }


def build_reading(
    text: str,
    *,
    title: str,
    cefr: str,
    meta: dict,
) -> dict:
    chapters = split_chapters(strip_source_headers(text))
    articles: list[dict] = []
    for i, (heading, body) in enumerate(chapters):
        paras = [p.strip() for p in re.split(r"\n\s*\n", body) if p.strip()]
        sents = sentences_from(body, min_words=3, max_words=40)
        articles.append(
            {
                "index": i,
                "heading": heading,
                "paragraphs": paras,
                "sentence_count": len(sents),
                "suggested_chunks": chunk_sentences(sents, size=5),
            }
        )
    return {
        "schema": "acquireenglish.reading_draft.v1",
        "title": title,
        "cefr": cefr,
        "namespace": "reading",
        "media_policy": "text_only_here; upload audio/images to OSS reading/",
        "source_meta": {
            "words": meta.get("words") or meta.get("total_words"),
            "sources": [
                s.get("filename")
                for s in (meta.get("sources") or [])
                if isinstance(s, dict)
            ],
        },
        "articles": articles,
    }


def build_corpus_rows(
    text: str,
    *,
    cefr: str,
    scene: str,
    exams: list[str],
    min_words: int,
    max_words: int,
    limit: int,
) -> list[dict]:
    sents = sentences_from(
        strip_source_headers(text), min_words=min_words, max_words=max_words
    )
    rows: list[dict] = []
    for s in sents[:limit]:
        rows.append(
            {
                "sentence_en": s,
                "sentence_cn": "",
                "pattern": "",
                "scene_tags": [scene],
                "cefr_level": cefr,
                "exams": exams,
                "core_words": [],
                "sentence_type": "noun",
                "bind_object": "",
                "draft": True,
                "source": "book_to_skill",
            }
        )
    return rows


def run_word_clips(args: argparse.Namespace) -> int:
    if not args.srt:
        raise SystemExit("word_clips mode requires --srt")
    from srt_to_seeds import cues_to_seeds, parse_srt  # type: ignore

    srt_path = Path(args.srt)
    cues = parse_srt(srt_path.read_text(encoding="utf-8"))
    rows = cues_to_seeds(
        cues,
        video_id=args.video_id or srt_path.stem,
        video_title=args.video_title or args.title or srt_path.stem,
        video_url=args.video_url
        or f"misc/word_clips/samples/{args.video_id or srt_path.stem}.mp4",
        level=args.level or "初中",
        cefr=args.cefr,
        license_status=args.license_status,
        source_type=args.source_type or "audiobook_clip",
        min_words=args.min_words,
        pad=0.15,
    )
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(f"wrote {len(rows)} word_clip seeds → {out}")
    return 0


def resolve_input(args: argparse.Namespace) -> tuple[str, dict]:
    if args.workdir:
        return _load_text_from_workdir(Path(args.workdir))
    if args.text:
        path = Path(args.text)
        return path.read_text(encoding="utf-8"), {}
    raise SystemExit("provide --workdir or --text (word_clips may use --srt only)")


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(
        description="book-to-skill extract → AcquireEnglish seed drafts"
    )
    p.add_argument(
        "--mode",
        choices=("companion", "reading", "corpus", "word_clips"),
        required=True,
    )
    p.add_argument("--workdir", help="book-to-skill run dir with full_text.txt")
    p.add_argument("--text", help="full_text.txt or any plain chapter text")
    p.add_argument("--srt", help="timed subtitles for word_clips mode")
    p.add_argument("-o", "--out", required=True, help="output path")
    p.add_argument("--title", default="")
    p.add_argument("--cefr", default="A2")
    p.add_argument("--audience", default="school", help="kids|school|advanced")
    p.add_argument("--scene", default="general")
    p.add_argument("--exams", default="KET,中考", help="comma-separated exam tags")
    p.add_argument("--min-words", type=int, default=3)
    p.add_argument("--max-words", type=int, default=22)
    p.add_argument("--limit", type=int, default=500, help="corpus mode max rows")
    # word_clips passthrough
    p.add_argument("--video-id", default="")
    p.add_argument("--video-title", default="")
    p.add_argument("--video-url", default="")
    p.add_argument("--level", default="")
    p.add_argument("--license-status", default="pending_rights")
    p.add_argument("--source-type", default="audiobook_clip")
    args = p.parse_args(argv)

    if args.mode == "word_clips":
        return run_word_clips(args)

    text, meta = resolve_input(args)
    title = args.title or (
        (meta.get("sources") or [{}])[0].get("filename")
        if isinstance(meta.get("sources"), list) and meta.get("sources")
        else "untitled"
    )
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    if args.mode == "companion":
        payload = build_companion(
            text,
            title=str(title),
            cefr=args.cefr,
            audience=args.audience,
            meta=meta if isinstance(meta, dict) else {},
        )
        out.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        n_chunks = sum(len(s.get("chunks") or []) for s in payload["sections"])
        print(f"wrote companion plan ({n_chunks} chunks) → {out}")
        return 0

    if args.mode == "reading":
        payload = build_reading(
            text,
            title=str(title),
            cefr=args.cefr,
            meta=meta if isinstance(meta, dict) else {},
        )
        out.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"wrote reading draft ({len(payload['articles'])} articles) → {out}")
        return 0

    # corpus
    exams = [e.strip() for e in args.exams.split(",") if e.strip()]
    rows = build_corpus_rows(
        text,
        cefr=args.cefr,
        scene=args.scene,
        exams=exams,
        min_words=args.min_words,
        max_words=args.max_words,
        limit=args.limit,
    )
    with out.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(f"wrote {len(rows)} corpus candidates → {out}")
    print("note: fill bind_object / core_words before merging into shared/data/seeds/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
