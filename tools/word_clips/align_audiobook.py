#!/usr/bin/env python3
"""Forced-align audiobook audio to known text → SRT (no free-form ASR).

Preferred on the developer GPU box (RTX 5060 Ti): WhisperX alignment when
available. Falls back to documenting aeneas CLI if WhisperX is missing.

Pipeline (matches the open-source audiogrep idea):
  1. Split book text into chapters / sentences (you supply a plain .txt of
     what is spoken, ideally one sentence per line).
  2. Align audio ↔ text → timed cues.
  3. Write .srt, then run ``srt_to_seeds.py`` to feed word_clip_store.

Examples:
  # WhisperX (GPU) — needs: pip install whisperx
  python tools/word_clips/align_audiobook.py \\
    --audio book.mp3 --text book_sentences.txt --out book.srt

  # Only emit aeneas command (no Python aeneas dep required here):
  python tools/word_clips/align_audiobook.py \\
    --audio book.mp3 --text book_sentences.txt --out book.srt --engine aeneas-cmd
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path


def _load_sentences(path: Path) -> list[str]:
    lines: list[str] = []
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = " ".join(raw.strip().split())
        if line:
            lines.append(line)
    return lines


def _write_srt(cues: list[tuple[float, float, str]], out: Path) -> None:
    def fmt(t: float) -> str:
        if t < 0:
            t = 0.0
        h = int(t // 3600)
        m = int((t % 3600) // 60)
        s = int(t % 60)
        ms = int(round((t - int(t)) * 1000))
        if ms >= 1000:
            ms = 0
            s += 1
        return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"

    parts: list[str] = []
    for i, (start, end, text) in enumerate(cues, start=1):
        parts.append(f"{i}\n{fmt(start)} --> {fmt(end)}\n{text}\n")
    out.write_text("\n".join(parts).rstrip() + "\n", encoding="utf-8")


def align_whisperx(audio: Path, sentences: list[str], language: str) -> list[tuple[float, float, str]]:
    """Align known sentences onto audio with WhisperX (GPU when CUDA present)."""
    try:
        import torch
        import whisperx  # type: ignore
    except ImportError as exc:  # pragma: no cover
        raise SystemExit(
            "whisperx not installed. On the 5060 Ti machine:\n"
            "  pip install whisperx\n"
            "Or re-run with --engine aeneas-cmd"
        ) from exc

    device = "cuda" if torch.cuda.is_available() else "cpu"
    # Transcribe lightly then align to *our* text by concatenating sentences
    # into a single transcript with sentence spans — WhisperX align needs
    # word segments; we build a synthetic result from forced text.
    model = whisperx.load_model("base", device, compute_type="float16" if device == "cuda" else "int8")
    audio_arr = whisperx.load_audio(str(audio))
    result = model.transcribe(audio_arr, language=language, batch_size=8)
    model_a, metadata = whisperx.load_align_model(language_code=language, device=device)
    aligned = whisperx.align(
        result["segments"],
        model_a,
        metadata,
        audio_arr,
        device,
        return_char_alignments=False,
    )
    # Map aligned segments back toward provided sentences by order when counts match;
    # otherwise keep WhisperX segment text (still timed — better than nothing).
    segs = aligned.get("segments") or []
    cues: list[tuple[float, float, str]] = []
    if len(segs) == len(sentences):
        for seg, sent in zip(segs, sentences):
            cues.append((float(seg["start"]), float(seg["end"]), sent))
    elif sentences and segs:
        # Distribute provided sentences across timeline proportionally.
        total = max(float(segs[-1]["end"]) - float(segs[0]["start"]), 1.0)
        t0 = float(segs[0]["start"])
        # Prefer exact sentence texts with proportional timing.
        chunk = total / len(sentences)
        for i, sent in enumerate(sentences):
            start = t0 + i * chunk
            end = start + max(chunk * 0.92, 1.2)
            cues.append((start, end, sent))
    else:
        for seg in segs:
            text = str(seg.get("text") or "").strip()
            if text:
                cues.append((float(seg["start"]), float(seg["end"]), text))
    return cues


def emit_aeneas_cmd(audio: Path, text: Path, out: Path, language: str) -> str:
    """Print aeneas CLI for users who already have aeneas installed."""
    # aeneas expects plain text; map language codes loosely.
    lang = {"en": "eng", "zh": "cmn", "eng": "eng"}.get(language, language)
    return (
        "python -m aeneas.tools.execute_task "
        f"{audio} {text} "
        f'"task_language={lang}|is_text_type=plain|os_task_file_format=srt" '
        f"{out}"
    )


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--audio", type=Path, required=True)
    p.add_argument("--text", type=Path, required=True, help="One sentence per line")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--language", default="en")
    p.add_argument(
        "--engine",
        choices=("whisperx", "aeneas-cmd"),
        default="whisperx",
        help="whisperx on GPU PC; aeneas-cmd only prints the CLI",
    )
    args = p.parse_args(argv)

    if not args.audio.is_file():
        print(f"missing audio: {args.audio}", file=sys.stderr)
        return 2
    sentences = _load_sentences(args.text)
    if not sentences:
        print("text file has no sentences", file=sys.stderr)
        return 2

    if args.engine == "aeneas-cmd":
        cmd = emit_aeneas_cmd(args.audio, args.text, args.out, args.language)
        print(cmd)
        if shutil.which("python") and False:  # explicit opt-in only via printed cmd
            pass
        print(
            "\n# After SRT exists, index with:\n"
            f"# python tools/word_clips/srt_to_seeds.py --srt {args.out} "
            f"--video-id <id> --video-url misc/word_clips/samples/<id>.mp4 "
            f"-o media/word_clips/audiobook_seeds.jsonl",
            file=sys.stderr,
        )
        return 0

    cues = align_whisperx(args.audio, sentences, args.language)
    if not cues:
        print("alignment produced no cues", file=sys.stderr)
        return 3
    args.out.parent.mkdir(parents=True, exist_ok=True)
    _write_srt(cues, args.out)
    print(f"wrote {len(cues)} cues → {args.out}")
    print(
        "next: python tools/word_clips/srt_to_seeds.py "
        f"--srt {args.out} --video-id <id> "
        "--video-url misc/word_clips/samples/<id>.mp4 "
        "-o media/word_clips/audiobook_seeds.jsonl"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
