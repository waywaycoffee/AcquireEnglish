#!/usr/bin/python3
"""Inventory / stage / wire authorized NCE lesson audio (never into the APK).

Scans a licensed drop for mp3/wav/m4a (+ optional lrc/srt), maps files to
curriculum lesson ids, stages blobs under the OSS reading layout, and writes
``audioRel`` / timings into lesson packs.

OSS object layout (Range-friendly progressive MP3)::

    {OSS_KEY_PREFIX}/reading/nce/nce-book{N}/audio/{lesson:03d}.mp3
    # optional sentence timings sibling:
    {OSS_KEY_PREFIX}/reading/nce/nce-book{N}/audio/{lesson:03d}.lrc

Reading-relative key used in lesson JSON ``audioRel``::

    nce/nce-book{N}/audio/{lesson:03d}.mp3

点读 (tap-to-read) is live only when whole-lesson audio **and** sentence
``start``/``end`` (from LRC/SRT) are present → ``mode=timeline``.
Otherwise packs stay ``mode=segments`` text + optional whole-lesson play-only
once audio exists (Web Speech / play bar; no sentence seek).

Examples::

    python tools/nce_curriculum/ingest_audio.py --drop "docs/教材/新概念" --dry-run
    python tools/nce_curriculum/ingest_audio.py --drop "path/with/mp3" --stage tmp/nce_audio_stage --apply
    python tools/nce_curriculum/ingest_audio.py --stage tmp/nce_audio_stage --upload   # needs OSS_* via API env
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Iterable

EXPECTED = {1: 144, 2: 96, 3: 60, 4: 48}
AUDIO_EXT = {".mp3", ".wav", ".m4a", ".aac"}
TIMING_EXT = {".lrc", ".srt", ".vtt"}

_LESSON_RE = re.compile(
    r"(?:^|[_\-\s])(?:lesson|l|课)?\s*0*(?P<num>\d{1,3})(?:\D|$)",
    re.I,
)
_BOOK_RE = re.compile(
    r"(?:book|册|第)\s*([1-4])|nce[-_]?book?\s*([1-4])|新概念\s*([1-4])",
    re.I,
)


@dataclass
class AudioHit:
    path: str
    book: int | None
    lesson: int | None
    kind: str  # audio | timing
    ext: str
    bytes: int
    mapped: bool = False
    oss_rel: str = ""  # reading-relative
    note: str = ""


@dataclass
class BookAudioStats:
    book: int
    expected: int
    with_audio: int = 0
    with_timings: int = 0
    lessons_with_audio: list[int] = field(default_factory=list)
    lessons_with_timings: list[int] = field(default_factory=list)
    tap_read: str = "none"  # live | play_only | none


def _clean_rel(path: Path, root: Path) -> str:
    try:
        return str(path.relative_to(root)).replace("\\", "/")
    except ValueError:
        return str(path)


def _guess_book(path: Path, drop: Path) -> int | None:
    text = _clean_rel(path, drop)
    m = _BOOK_RE.search(text)
    if not m:
        return None
    for g in m.groups():
        if g:
            return int(g)
    return None


def _guess_lesson(path: Path) -> int | None:
    stem = path.stem
    # Prefer strict NNN / LessonNNN stems.
    m = re.fullmatch(r"(?:lesson|l)?0*(\d{1,3})", stem, re.I)
    if m:
        return int(m.group(1))
    m = _LESSON_RE.search(stem)
    if m:
        return int(m.group("num"))
    # Parent folder like lesson_012 /
    m = _LESSON_RE.search(path.parent.name)
    if m:
        return int(m.group("num"))
    return None


def inventory_audio(drop: Path) -> list[AudioHit]:
    hits: list[AudioHit] = []
    if not drop.is_dir():
        return hits
    for path in sorted(drop.rglob("*")):
        if not path.is_file():
            continue
        ext = path.suffix.lower()
        if ext in AUDIO_EXT:
            kind = "audio"
        elif ext in TIMING_EXT:
            kind = "timing"
        else:
            continue
        book = _guess_book(path, drop)
        lesson = _guess_lesson(path)
        if book is not None and lesson is not None:
            if lesson < 1 or lesson > EXPECTED.get(book, 0):
                hit = AudioHit(
                    path=_clean_rel(path, drop),
                    book=book,
                    lesson=lesson,
                    kind=kind,
                    ext=ext,
                    bytes=path.stat().st_size,
                    mapped=False,
                    note="lesson out of range for book",
                )
            else:
                oss_rel = f"nce/nce-book{book}/audio/{lesson:03d}{ext if kind == 'audio' else ext}"
                if kind == "audio":
                    # Normalize staged audio to .mp3 key even if source is wav/m4a
                    # (object keeps real extension for Content-Type).
                    oss_rel = f"nce/nce-book{book}/audio/{lesson:03d}{ext}"
                else:
                    oss_rel = f"nce/nce-book{book}/audio/{lesson:03d}{ext}"
                hit = AudioHit(
                    path=_clean_rel(path, drop),
                    book=book,
                    lesson=lesson,
                    kind=kind,
                    ext=ext,
                    bytes=path.stat().st_size,
                    mapped=True,
                    oss_rel=oss_rel,
                )
        else:
            hit = AudioHit(
                path=_clean_rel(path, drop),
                book=book,
                lesson=lesson,
                kind=kind,
                ext=ext,
                bytes=path.stat().st_size,
                mapped=False,
                note="could not map to book/lesson",
            )
        hits.append(hit)
    return hits


def _parse_lrc(text: str) -> list[tuple[float, str]]:
    """Return [(start_sec, line), ...] from simple LRC."""
    rows: list[tuple[float, str]] = []
    for raw in text.splitlines():
        m = re.match(
            r"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.+)$",
            raw.strip(),
        )
        if not m:
            continue
        mins, secs, frac, line = m.groups()
        frac_v = 0.0
        if frac:
            frac_v = int(frac.ljust(3, "0")[:3]) / 1000.0
        start = int(mins) * 60 + int(secs) + frac_v
        line = line.strip()
        if line:
            rows.append((start, line))
    return rows


def _parse_srt(text: str) -> list[tuple[float, float, str]]:
    blocks = re.split(r"\n\s*\n", text.replace("\r\n", "\n").strip())
    out: list[tuple[float, float, str]] = []
    ts = re.compile(
        r"(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*"
        r"(\d{2}):(\d{2}):(\d{2})[,.](\d{3})"
    )

    def _t(h: str, m: str, s: str, ms: str) -> float:
        return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000.0

    for block in blocks:
        lines = [ln for ln in block.split("\n") if ln.strip()]
        if len(lines) < 2:
            continue
        m = ts.search(lines[0]) or (ts.search(lines[1]) if len(lines) > 1 else None)
        if not m:
            continue
        start = _t(*m.groups()[:4])
        end = _t(*m.groups()[4:])
        body_idx = 1 if ts.search(lines[0]) else 2
        body = " ".join(lines[body_idx:]).strip()
        if body:
            out.append((start, end, body))
    return out


def _apply_timings_to_pack(pack: dict[str, Any], timing_path: Path) -> bool:
    """Merge sentence start/end from LRC/SRT onto existing pack sentences.

    Returns True when at least one timing was applied.
    """
    text = timing_path.read_text(encoding="utf-8", errors="ignore")
    sentences = pack.get("sentences") if isinstance(pack.get("sentences"), list) else []
    if not sentences:
        return False
    ext = timing_path.suffix.lower()
    applied = 0
    if ext == ".lrc":
        rows = _parse_lrc(text)
        for i, sent in enumerate(sentences):
            if not isinstance(sent, dict):
                continue
            if i >= len(rows):
                break
            start, _line = rows[i]
            end = rows[i + 1][0] if i + 1 < len(rows) else start + 2.5
            sent["start"] = round(float(start), 3)
            sent["end"] = round(float(end), 3)
            applied += 1
    elif ext in {".srt", ".vtt"}:
        rows = _parse_srt(text)
        for i, sent in enumerate(sentences):
            if not isinstance(sent, dict):
                continue
            if i >= len(rows):
                break
            start, end, _body = rows[i]
            sent["start"] = round(float(start), 3)
            sent["end"] = round(float(end), 3)
            applied += 1
    return applied > 0


def stage_and_wire(
    drop: Path,
    hits: list[AudioHit],
    *,
    api_out: Path,
    stage_out: Path | None,
    apply: bool,
) -> dict[str, Any]:
    by_lesson: dict[tuple[int, int], dict[str, Path]] = {}
    for hit in hits:
        if not hit.mapped or hit.book is None or hit.lesson is None:
            continue
        src = drop / hit.path
        if not src.is_file():
            continue
        slot = by_lesson.setdefault((hit.book, hit.lesson), {})
        slot[hit.kind] = src
        if stage_out is not None:
            dest = stage_out / hit.oss_rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            if apply or True:
                # Always stage copies when stage_out is set (safe; not in APK).
                shutil.copy2(src, dest)

    stats: dict[int, BookAudioStats] = {
        b: BookAudioStats(book=b, expected=EXPECTED[b]) for b in EXPECTED
    }
    wired = 0
    for (book, lesson), files in sorted(by_lesson.items()):
        audio_src = files.get("audio")
        timing_src = files.get("timing")
        if audio_src is None:
            continue
        ext = audio_src.suffix.lower()
        audio_rel = f"nce/nce-book{book}/audio/{lesson:03d}{ext}"
        pack_path = api_out / f"book{book}" / "lessons" / f"{lesson:03d}.json"
        pack: dict[str, Any]
        if pack_path.is_file():
            pack = json.loads(pack_path.read_text(encoding="utf-8"))
        else:
            pack = {
                "schemaVersion": 1,
                "book": book,
                "lesson": lesson,
                "title": f"Lesson {lesson}",
                "titleZh": "",
                "langMode": "en",
                "sentences": [],
                "source": "audio_only_stub",
            }
        has_timings = False
        if timing_src is not None and pack.get("sentences"):
            has_timings = _apply_timings_to_pack(pack, timing_src)
        pack["audioRel"] = audio_rel
        pack["ossKey"] = f"media/reading/{audio_rel}"
        pack["mode"] = "timeline" if has_timings else "timeline"
        # Without sentence timings, timeline still plays whole lesson; H5 cannot
        # seek per sentence → product treats as play-only until timings land.
        pack["tapRead"] = "live" if has_timings else "play_only"
        if apply and (pack.get("sentences") or audio_src):
            pack_path.parent.mkdir(parents=True, exist_ok=True)
            pack_path.write_text(
                json.dumps(pack, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
            wired += 1
        st = stats[book]
        if lesson not in st.lessons_with_audio:
            st.lessons_with_audio.append(lesson)
            st.with_audio += 1
        if has_timings and lesson not in st.lessons_with_timings:
            st.lessons_with_timings.append(lesson)
            st.with_timings += 1

    for book, st in stats.items():
        if st.with_timings > 0 and st.with_audio == st.expected:
            st.tap_read = "live"
        elif st.with_audio > 0:
            st.tap_read = "play_only"
        else:
            st.tap_read = "none"
        if apply:
            _rewrite_book_media_flags(api_out, book, st)

    return {
        "wired_packs": wired,
        "mapped_lessons": len(by_lesson),
        "books": {str(b): asdict(stats[b]) for b in EXPECTED},
    }


def _rewrite_book_media_flags(api_out: Path, book: int, st: BookAudioStats) -> None:
    path = api_out / f"book{book}" / "book.json"
    if not path.is_file():
        return
    index = json.loads(path.read_text(encoding="utf-8"))
    audio_set = set(st.lessons_with_audio)
    timing_set = set(st.lessons_with_timings)
    for row in index.get("lessons") or []:
        if not isinstance(row, dict):
            continue
        num = int(row.get("lesson") or 0)
        has_audio = num in audio_set
        row["has_media"] = has_audio
        row["tap_read"] = (
            "live" if num in timing_set else ("play_only" if has_audio else "none")
        )
        if has_audio:
            # Prefer whatever extension was staged; default .mp3 key for clients.
            row["audio_rel"] = f"nce/nce-book{book}/audio/{num:03d}.mp3"
            row["oss_key"] = f"media/reading/nce/nce-book{book}/audio/{num:03d}.mp3"
        else:
            row.pop("audio_rel", None)
            row.pop("oss_key", None)
    index["has_media"] = st.with_audio > 0
    index["audio_lesson_count"] = st.with_audio
    index["timing_lesson_count"] = st.with_timings
    index["tap_read"] = st.tap_read
    index["audio_namespace"] = f"media/reading/nce/nce-book{book}/audio"
    path.write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def upload_stage(stage_out: Path) -> list[str]:
    """Upload staged reading/nce/... files to OSS via API oss_storage helpers."""
    import sys

    api_root = Path(__file__).resolve().parents[2] / "services" / "api"
    sys.path.insert(0, str(api_root))
    from app.services import oss_storage  # type: ignore

    if not oss_storage.oss_configured():
        raise SystemExit("OSS is not configured (set OSS_* in services/api/.env)")
    uploaded: list[str] = []
    root = stage_out
    # Stage layout mirrors reading-relative paths under stage_out/
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        if path.suffix.lower() not in AUDIO_EXT | TIMING_EXT:
            continue
        rel = path.relative_to(root).as_posix()
        # Media-cache relative includes namespace: reading/{rel}
        media_rel = f"reading/{rel}" if not rel.startswith("reading/") else rel
        key = oss_storage.put_file(media_rel, path)
        uploaded.append(key)
        print(f"  uploaded {key}")
    return uploaded


def planned_keys() -> dict[str, Any]:
    """Document intended OSS keys even when the drop has no audio yet."""
    books = {}
    for book, expected in EXPECTED.items():
        books[str(book)] = {
            "audio_namespace": f"media/reading/nce/nce-book{book}/audio",
            "example_key": f"media/reading/nce/nce-book{book}/audio/001.mp3",
            "lesson_count_expected": expected,
            "pattern": f"media/reading/nce/nce-book{book}/audio/{{lesson:03d}}.mp3",
        }
    return {
        "namespace": "reading",
        "oss_key_prefix_note": "Actual object key = {OSS_KEY_PREFIX}/{media_rel}",
        "books": books,
    }


def main(argv: Iterable[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--drop", type=Path, default=Path("docs/教材/新概念"))
    parser.add_argument(
        "--api-out",
        type=Path,
        default=Path("services/api/data/curriculum/nce"),
    )
    parser.add_argument(
        "--stage",
        type=Path,
        default=Path("tmp/nce_audio_stage"),
        help="Local staging dir mirroring reading-relative OSS keys (gitignored).",
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Write audioRel/timings into lesson packs + book.json media flags.",
    )
    parser.add_argument(
        "--upload",
        action="store_true",
        help="Upload staged files to OSS (requires OSS_*).",
    )
    parser.add_argument("--dry-run", action="store_true", help="Inventory only.")
    parser.add_argument("--summary-json", type=Path, default=None)
    args = parser.parse_args(list(argv) if argv is not None else None)

    hits = inventory_audio(args.drop)
    mapped = [h for h in hits if h.mapped]
    unmapped = [h for h in hits if not h.mapped]
    print(
        f"Drop {args.drop}: audio/timing files={len(hits)} "
        f"mapped={len(mapped)} unmapped={len(unmapped)}"
    )
    for h in hits[:40]:
        print(
            f"  [{h.kind}] book={h.book} lesson={h.lesson} "
            f"mapped={h.mapped} {h.path} -> {h.oss_rel or '-'}"
        )
    if len(hits) > 40:
        print(f"  … {len(hits) - 40} more")

    result: dict[str, Any] = {
        "drop": str(args.drop),
        "inventory": {
            "total": len(hits),
            "mapped": len(mapped),
            "unmapped": len(unmapped),
            "audio": sum(1 for h in hits if h.kind == "audio"),
            "timing": sum(1 for h in hits if h.kind == "timing"),
        },
        "planned_oss": planned_keys(),
        "hits": [asdict(h) for h in hits],
    }

    if args.dry_run or (not hits and not args.upload):
        # Still emit empty per-book coverage for the report.
        result["books"] = {
            str(b): asdict(BookAudioStats(book=b, expected=EXPECTED[b], tap_read="none"))
            for b in EXPECTED
        }
        result["verdict"] = (
            "No audio in drop — keep has_media=false; "
            "点读 not live (text-only / Web Speech fallback)."
        )
    else:
        wire = stage_and_wire(
            args.drop,
            hits,
            api_out=args.api_out,
            stage_out=None if args.dry_run else args.stage,
            apply=bool(args.apply) and not args.dry_run,
        )
        result.update(wire)
        result["stage"] = str(args.stage)
        result["verdict"] = (
            "Audio staged/wired"
            if wire.get("mapped_lessons")
            else "No mappable audio"
        )

    if args.upload and not args.dry_run:
        if not args.stage.is_dir():
            raise SystemExit(f"stage dir missing: {args.stage}")
        keys = upload_stage(args.stage)
        result["uploaded_keys"] = keys
        result["uploaded_count"] = len(keys)

    print("Coverage:", {k: v for k, v in (result.get("books") or {}).items()})
    print("Verdict:", result.get("verdict"))
    if args.summary_json:
        args.summary_json.parent.mkdir(parents=True, exist_ok=True)
        args.summary_json.write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )


if __name__ == "__main__":
    main()
