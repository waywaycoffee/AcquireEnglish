#!/usr/bin/env python3
"""Index a local mirror of OSS sample films (video + sidecar .srt) → JSONL.

This is the production bridge for "search dialogue in sample media already
on OSS". Workflow:

  1. Sync (or download) cleared/sample clips from OSS into a cache dir, e.g.
       media/word_clips/samples/*.mp4
       media/word_clips/samples/*.srt
  2. Run this script → media/word_clips/oss_sample_seeds.jsonl
  3. Restart API (or hit search once) so word_clip_store upserts the JSONL.

Optional local explorer: point [say-the-line](https://github.com/alex-colleran/say-the-line)
at the same cache via Jellyfin for browsing/cutting. App search still goes
through ``/api/words/clips/search`` (never talk to say-the-line from the APK).

Example:
  python tools/word_clips/index_oss_samples.py \\
    --dir media/word_clips/samples \\
    --url-prefix misc/word_clips/samples \\
    --source-type sample_film \\
    --cleared-channels bob,volka \\
    --license-status pending_rights \\
    -o media/word_clips/oss_sample_seeds.jsonl

``--cleared-channels`` overrides ``--license-status`` for videos nested under
those folder names (Bob / Volka have written authorization → ``cleared``).
Other sample_film rows keep ``--license-status`` (default ``pending_rights``
when you want a safe mixed-tree index).
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

# Reuse SRT → seed conversion from sibling module.
_TOOLS = Path(__file__).resolve().parent
if str(_TOOLS) not in sys.path:
    sys.path.insert(0, str(_TOOLS))

from srt_to_seeds import cues_to_seeds, parse_srt  # noqa: E402

_VIDEO_EXT = {".mp4", ".mkv", ".webm", ".m4v", ".mov"}
# Channels with written authorization to serve in /api/words/clips/search.
_DEFAULT_CLEARED_CHANNELS = ("bob", "volka")


def _sidecar_srt(video: Path) -> Path | None:
    stem = video.with_suffix("")
    for cand in (
        Path(f"{stem}.en.srt"),
        Path(f"{stem}.en-US.srt"),
        Path(f"{stem}.eng.srt"),
        stem.with_suffix(".srt"),
        stem.with_suffix(".vtt"),
    ):
        if cand.is_file():
            return cand
    # Fallback: any en*.srt next to the video.
    matches = sorted(video.parent.glob(f"{video.stem}.en*.srt"))
    for cand in matches:
        if cand.is_file() and cand.stat().st_size > 40:
            return cand
    return None


def _video_id_for(video: Path, root: Path) -> str:
    """Prefer channel_youtubeId when nested under bob/volka/."""
    rel = video.relative_to(root)
    parts = rel.parts
    if len(parts) >= 2 and parts[0] in {"bob", "volka", "bbc"}:
        return f"{parts[0]}_{video.stem}"[:80]
    return f"oss_{video.stem}"[:80]


def _channel_for(video: Path, root: Path) -> str | None:
    parts = video.relative_to(root).parts
    if len(parts) >= 2:
        return parts[0].lower()
    return None


def _license_for(
    video: Path,
    root: Path,
    *,
    default_status: str,
    cleared_channels: set[str],
) -> str:
    ch = _channel_for(video, root)
    if ch and ch in cleared_channels:
        return "cleared"
    return default_status


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--dir",
        type=Path,
        required=True,
        help="Local folder mirroring OSS samples (video + .srt pairs)",
    )
    p.add_argument(
        "--url-prefix",
        default="misc/word_clips/samples",
        help="Relative media path prefix stored in seeds (OSS key under media/)",
    )
    p.add_argument("--level", default="初中")
    p.add_argument("--cefr", default="A2")
    p.add_argument(
        "--license-status",
        default="pending_rights",
        help=(
            "Default for videos not under --cleared-channels "
            "(cleared | pending_rights | review | blocked)"
        ),
    )
    p.add_argument(
        "--cleared-channels",
        default=",".join(_DEFAULT_CLEARED_CHANNELS),
        help=(
            "Comma list of channel folders with written authorization "
            "(force license_status=cleared). Empty string disables."
        ),
    )
    p.add_argument(
        "--source-type",
        default="sample_film",
        choices=("sample_film", "licensed_clip", "audiobook_clip", "teaching_clip"),
    )
    p.add_argument("--min-words", type=int, default=3)
    p.add_argument("--pad", type=float, default=0.35)
    p.add_argument("-o", "--output", type=Path, required=True)
    args = p.parse_args(argv)

    root = args.dir
    if not root.is_dir():
        print(f"not a directory: {root}", file=sys.stderr)
        return 2

    cleared_channels = {
        c.strip().lower()
        for c in str(args.cleared_channels or "").split(",")
        if c.strip()
    }

    videos = sorted(
        f for f in root.rglob("*") if f.is_file() and f.suffix.lower() in _VIDEO_EXT
    )
    if not videos:
        print(f"no videos under {root}", file=sys.stderr)
        return 2

    prefix = args.url_prefix.strip().strip("/")
    all_rows: list[dict] = []
    skipped = 0
    cleared_n = 0
    for video in videos:
        srt = _sidecar_srt(video)
        if srt is None:
            print(f"skip (no srt): {video.relative_to(root).as_posix()}", file=sys.stderr)
            skipped += 1
            continue
        rel = video.relative_to(root).as_posix()
        video_url = f"{prefix}/{rel}"
        video_id = _video_id_for(video, root)
        parent = video.parent.name
        title = f"{parent}/{video.stem}" if parent not in {".", root.name} else video.stem
        license_status = _license_for(
            video,
            root,
            default_status=args.license_status,
            cleared_channels=cleared_channels,
        )
        if license_status == "cleared":
            cleared_n += 1
        cues = parse_srt(srt.read_text(encoding="utf-8", errors="replace"))
        rows = cues_to_seeds(
            cues,
            video_id=video_id,
            video_title=title.replace("_", " "),
            video_url=video_url,
            level=args.level,
            cefr=args.cefr,
            license_status=license_status,
            source_type=args.source_type,
            min_words=args.min_words,
            pad=args.pad,
        )
        all_rows.extend(rows)
        print(f"{rel}: {len(rows)} cues → {video_id} ({license_status})")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    import json

    with args.output.open("w", encoding="utf-8") as fh:
        for row in all_rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(
        f"wrote {len(all_rows)} seeds → {args.output} "
        f"(skipped {skipped} videos; cleared videos={cleared_n}; "
        f"cleared_channels={sorted(cleared_channels) or 'none'})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
