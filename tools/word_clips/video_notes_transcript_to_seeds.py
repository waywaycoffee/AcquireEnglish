#!/usr/bin/env python3
"""Convert video-transcribe / video-notes ``transcript.json`` → SRT / seed JSONL.

Upstream skill: [Paldom/video-to-skill](https://github.com/Paldom/video-to-skill)
(``video-notes`` orchestrates ``video-transcribe`` → ``transcript.json``).

AcquireEnglish policy:
  1. Prefer platform EN captions (yt-dlp / ``ingest_youtube_en_srt.py``) when the
     channel already has downloadable CC — Bob/Volka stay on that path.
  2. Use ``video-transcribe`` when you need the caption ladder + quality verdict
     (manual → original-language auto → local ASR) on a one-off URL or local file.
  3. This adapter only maps timed segments → ``srt_to_seeds`` rows; it does not
     download media or run ASR.
  4. Default ``license_status=pending_rights`` — only flip to ``cleared`` for
     authorized / PD / in-house sources.
  5. Media stays on OSS; never ship into the APK.

Examples:
  # After /video-transcribe or /video-notes wrote a workdir:
  python tools/word_clips/video_notes_transcript_to_seeds.py \\
    --transcript /tmp/vt-demo/transcript.json \\
    --video-url misc/word_clips/samples/demo/abc.mp4 \\
    --srt-out tools/word_clips/cache/demo.en.srt \\
    -o tools/word_clips/cache/demo_seeds.jsonl

  # Workdir that also has metadata.json (title / video_id filled automatically):
  python tools/word_clips/video_notes_transcript_to_seeds.py \\
    --workdir /tmp/vt-demo \\
    --video-url misc/word_clips/samples/demo/abc.mp4 \\
    -o tools/word_clips/cache/demo_seeds.jsonl
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
if str(Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from srt_to_seeds import cues_to_seeds  # noqa: E402


def _ms_to_srt_ts(ms: int) -> str:
    if ms < 0:
        ms = 0
    h, rem = divmod(ms, 3_600_000)
    m, rem = divmod(rem, 60_000)
    s, milli = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{milli:03d}"


def load_transcript(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"transcript must be an object: {path}")
    segs = data.get("segments")
    if not isinstance(segs, list) or not segs:
        raise ValueError(f"no segments in {path}")
    return data


def load_metadata(path: Path | None) -> dict:
    if path is None or not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def segments_to_cues(segments: list[dict]) -> list[tuple[float, float, str]]:
    cues: list[tuple[float, float, str]] = []
    for seg in segments:
        if not isinstance(seg, dict):
            continue
        try:
            start_ms = int(seg["start_ms"])
            end_ms = int(seg["end_ms"])
        except (KeyError, TypeError, ValueError):
            continue
        text = " ".join(str(seg.get("text") or "").split()).strip()
        if not text:
            continue
        start = start_ms / 1000.0
        end = end_ms / 1000.0
        if end <= start:
            end = start + 2.0
        cues.append((start, end, text))
    return cues


def cues_to_srt(cues: list[tuple[float, float, str]]) -> str:
    lines: list[str] = []
    for i, (start, end, text) in enumerate(cues, start=1):
        lines.append(str(i))
        lines.append(
            f"{_ms_to_srt_ts(int(round(start * 1000)))} --> "
            f"{_ms_to_srt_ts(int(round(end * 1000)))}"
        )
        lines.append(text)
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def quality_summary(transcript: dict) -> str:
    q = transcript.get("quality") or {}
    if not isinstance(q, dict):
        return ""
    status = q.get("status") or "?"
    reasons = q.get("reasons") or []
    if isinstance(reasons, list) and reasons:
        return f"{status} ({', '.join(str(r) for r in reasons)})"
    return str(status)


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    src = p.add_mutually_exclusive_group(required=True)
    src.add_argument("--transcript", type=Path, help="Path to transcript.json")
    src.add_argument(
        "--workdir",
        type=Path,
        help="video-transcribe / video-notes workdir (expects transcript.json)",
    )
    p.add_argument(
        "--metadata",
        type=Path,
        default=None,
        help="Optional metadata.json (default: sibling of transcript or workdir)",
    )
    p.add_argument(
        "--video-url",
        required=True,
        help="Relative OSS/media path, e.g. misc/word_clips/samples/foo.mp4",
    )
    p.add_argument("--video-id", default="", help="Override metadata.video_id")
    p.add_argument("--video-title", default="", help="Override metadata.title")
    p.add_argument("--level", default="初中")
    p.add_argument("--cefr", default="A2")
    p.add_argument(
        "--license-status",
        default="pending_rights",
        help="Default pending_rights; use cleared only for authorized/PD/in-house",
    )
    p.add_argument(
        "--source-type",
        default="sample_film",
        choices=("audiobook_clip", "teaching_clip", "licensed_clip", "sample_film"),
    )
    p.add_argument("--min-words", type=int, default=3)
    p.add_argument("--pad", type=float, default=0.35)
    p.add_argument(
        "--srt-out",
        type=Path,
        default=None,
        help="Optional .srt sidecar (for index_oss_samples / cache)",
    )
    p.add_argument("-o", "--output", type=Path, default=None, help="JSONL seeds path")
    p.add_argument("--append", action="store_true")
    p.add_argument(
        "--allow-fail-quality",
        action="store_true",
        help="Still emit seeds when transcript.quality.status == fail",
    )
    args = p.parse_args(argv)

    if args.workdir:
        tpath = args.workdir / "transcript.json"
        mpath = args.metadata or (args.workdir / "metadata.json")
    else:
        tpath = args.transcript
        mpath = args.metadata or (tpath.parent / "metadata.json")

    transcript = load_transcript(tpath)
    meta = load_metadata(mpath)

    status = ((transcript.get("quality") or {}) or {}).get("status")
    if status == "fail" and not args.allow_fail_quality:
        print(
            f"transcript quality=fail ({quality_summary(transcript)}); "
            "refusing to seed. Pass --allow-fail-quality to override.",
            file=sys.stderr,
        )
        return 2

    cues = segments_to_cues(list(transcript.get("segments") or []))
    if not cues:
        print(f"no usable cues from {tpath}", file=sys.stderr)
        return 2

    video_id = (
        (args.video_id or "").strip()
        or str(meta.get("video_id") or "").strip()
        or tpath.parent.name
    )
    video_title = (
        (args.video_title or "").strip()
        or str(meta.get("title") or "").strip()
        or video_id
    )

    if args.srt_out:
        args.srt_out.parent.mkdir(parents=True, exist_ok=True)
        args.srt_out.write_text(cues_to_srt(cues), encoding="utf-8")
        print(f"wrote {len(cues)} cues → {args.srt_out}")

    if args.output is None:
        if args.srt_out is None:
            print("nothing to write: pass -o and/or --srt-out", file=sys.stderr)
            return 2
        kind = transcript.get("kind") or "?"
        track = transcript.get("track") or "?"
        print(
            f"ok cues={len(cues)} kind={kind} track={track} "
            f"quality={quality_summary(transcript) or 'n/a'}"
        )
        return 0

    rows = cues_to_seeds(
        cues,
        video_id=video_id,
        video_title=video_title,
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

    kind = transcript.get("kind") or "?"
    track = transcript.get("track") or "?"
    print(
        f"wrote {len(rows)} seeds → {args.output} "
        f"(cues={len(cues)} kind={kind} track={track} "
        f"quality={quality_summary(transcript) or 'n/a'})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
