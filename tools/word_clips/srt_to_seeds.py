#!/usr/bin/env python3
"""Convert a timed subtitle file into word_clip extra_seeds JSONL.

Each cue becomes one searchable sentence row for ``word_clip_store``.
Use after forced-alignment (WhisperX / aeneas) or when OSS samples already
ship with ``.srt``.

Example:
  python tools/word_clips/srt_to_seeds.py \\
    --srt path/to/book.srt \\
    --video-id audiobook_aesop_01 \\
    --video-title "Aesop · Public Domain" \\
    --video-url misc/word_clips/samples/aesop_01.mp4 \\
    --source-type audiobook_clip \\
    --level 初中 --cefr A2 \\
    -o media/word_clips/audiobook_seeds.jsonl
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

_TS_RE = re.compile(
    r"(?P<h>\d{2}):(?P<m>\d{2}):(?P<s>\d{2})[,.](?P<ms>\d{1,3})"
)
_WORD_RE = re.compile(r"[A-Za-z']+")


def _ts_to_sec(raw: str) -> float:
    m = _TS_RE.fullmatch(raw.strip())
    if not m:
        raise ValueError(f"bad timestamp: {raw!r}")
    ms = m.group("ms").ljust(3, "0")[:3]
    return (
        int(m.group("h")) * 3600
        + int(m.group("m")) * 60
        + int(m.group("s"))
        + int(ms) / 1000.0
    )


def parse_srt(text: str) -> list[tuple[float, float, str]]:
    """Return [(start, end, sentence), ...] from SRT/VTT-ish blocks."""
    # Strip WEBVTT header if present.
    body = re.sub(r"^WEBVTT.*?\n\n", "", text.lstrip(), count=1, flags=re.I | re.S)
    blocks = re.split(r"\n\s*\n", body.strip())
    cues: list[tuple[float, float, str]] = []
    for block in blocks:
        lines = [ln.strip() for ln in block.splitlines() if ln.strip()]
        if not lines:
            continue
        # Optional numeric index line.
        if lines[0].isdigit() and len(lines) >= 2:
            lines = lines[1:]
        if not lines:
            continue
        arrow = lines[0]
        if "-->" not in arrow:
            continue
        left, right = [p.strip() for p in arrow.split("-->", 1)]
        right = right.split()[0]  # drop VTT settings
        try:
            start = _ts_to_sec(left)
            end = _ts_to_sec(right)
        except ValueError:
            continue
        sentence = " ".join(lines[1:]).strip()
        sentence = re.sub(r"<[^>]+>", "", sentence)
        sentence = re.sub(r"\s+", " ", sentence).strip()
        if not sentence:
            continue
        if end <= start:
            end = start + 2.0
        cues.append((start, end, sentence))
    return cues


def cues_to_seeds(
    cues: list[tuple[float, float, str]],
    *,
    video_id: str,
    video_title: str,
    video_url: str,
    level: str,
    cefr: str,
    license_status: str,
    source_type: str,
    min_words: int,
    pad: float,
) -> list[dict[str, object]]:
    rows: list[dict[str, object]] = []
    for i, (start, end, sentence) in enumerate(cues):
        words = _WORD_RE.findall(sentence)
        if len(words) < min_words:
            continue
        prev_text = cues[i - 1][2] if i > 0 else ""
        next_text = cues[i + 1][2] if i + 1 < len(cues) else ""
        s = max(0.0, start - pad)
        e = end + pad
        rows.append(
            {
                "doc_id": f"{video_id}:srt:{i}",
                "video_id": video_id,
                "video_title": video_title,
                "video_url": video_url,
                "sentence_text": sentence,
                "prev_text": prev_text,
                "next_text": next_text,
                "start_ts": round(s, 2),
                "end_ts": round(e, 2),
                "level": level,
                "cefr": cefr,
                "license_status": license_status,
                "source_type": source_type,
            }
        )
    return rows


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--srt", required=True, type=Path, help="Input .srt / .vtt")
    p.add_argument("--video-id", required=True)
    p.add_argument("--video-title", default="")
    p.add_argument(
        "--video-url",
        required=True,
        help="Relative OSS/media path, e.g. misc/word_clips/samples/foo.mp4",
    )
    p.add_argument("--level", default="初中")
    p.add_argument("--cefr", default="A2")
    p.add_argument("--license-status", default="cleared")
    p.add_argument(
        "--source-type",
        default="audiobook_clip",
        choices=("audiobook_clip", "teaching_clip", "licensed_clip", "sample_film"),
    )
    p.add_argument("--min-words", type=int, default=3)
    p.add_argument("--pad", type=float, default=0.35, help="Seconds pad around cue")
    p.add_argument("-o", "--output", type=Path, required=True)
    p.add_argument("--append", action="store_true")
    args = p.parse_args(argv)

    text = args.srt.read_text(encoding="utf-8", errors="replace")
    cues = parse_srt(text)
    if not cues:
        print(f"no cues parsed from {args.srt}", file=sys.stderr)
        return 2
    title = args.video_title.strip() or args.video_id
    rows = cues_to_seeds(
        cues,
        video_id=args.video_id.strip(),
        video_title=title,
        video_url=args.video_url.strip(),
        level=args.level,
        cefr=args.cefr,
        license_status=args.license_status,
        source_type=args.source_type,
        min_words=args.min_words,
        pad=args.pad,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    mode = "a" if args.append else "w"
    with args.output.open(mode, encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(f"wrote {len(rows)} seeds → {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
