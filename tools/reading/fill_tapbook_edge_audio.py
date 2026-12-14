#!/usr/bin/env python3
"""Fill missing English (and optional ZH) page audio on existing TapBook packs via Edge TTS.

Used for magazine stubs that already have page images + enText but no mp3.
Writes audio under each book's assets/audio folders and updates book.json in place.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import re
import sys
from pathlib import Path

try:
    import edge_tts
except ImportError as exc:  # pragma: no cover
    raise SystemExit(f"edge-tts required: {exc}") from exc


TOKEN_RE = re.compile(r"[^\W_]+(?:[''][^\W_]+)*(?:-[^\W_]+)*", re.UNICODE)


def _chunk_text(text: str, max_chars: int = 1800) -> list[str]:
    text = " ".join(text.split())
    if len(text) <= max_chars:
        return [text] if text else []
    chunks: list[str] = []
    buf = ""
    for sentence in re.split(r"(?<=[.!?。！？])\s+", text):
        if not sentence:
            continue
        if len(buf) + len(sentence) + 1 <= max_chars:
            buf = f"{buf} {sentence}".strip()
            continue
        if buf:
            chunks.append(buf)
        if len(sentence) <= max_chars:
            buf = sentence
        else:
            for i in range(0, len(sentence), max_chars):
                chunks.append(sentence[i : i + max_chars])
            buf = ""
    if buf:
        chunks.append(buf)
    return chunks


async def _synth(text: str, voice: str, dest: Path, retries: int = 5) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    chunks = _chunk_text(text)
    if not chunks:
        raise RuntimeError("empty text")
    parts: list[bytes] = []
    for chunk in chunks:
        last: Exception | None = None
        blob: bytes | None = None
        for attempt in range(1, retries + 1):
            try:
                tmp = dest.with_suffix(f".part{len(parts)}.mp3")
                communicate = edge_tts.Communicate(chunk, voice)
                await communicate.save(str(tmp))
                if tmp.is_file() and tmp.stat().st_size > 200:
                    blob = tmp.read_bytes()
                    tmp.unlink(missing_ok=True)
                    break
                tmp.unlink(missing_ok=True)
                raise RuntimeError("empty audio")
            except Exception as exc:  # noqa: BLE001
                last = exc
                await asyncio.sleep(min(10, attempt * 1.5))
        if blob is None:
            raise RuntimeError(f"synth failed after {retries}: {last}")
        parts.append(blob)
    dest.write_bytes(b"".join(parts))


def _approx_timings(text: str, duration_sec: float) -> list[dict]:
    words = TOKEN_RE.findall(text)
    if not words or duration_sec <= 0:
        return []
    # Rough even split; karaoke is secondary for magazines.
    slot = duration_sec / max(1, len(words))
    out = []
    t = 0.0
    for w in words:
        out.append({"text": w, "start": round(t, 3), "duration": round(slot, 3)})
        t += slot
    return out


def _mp3_duration_sec(path: Path) -> float:
    # Lightweight: estimate from bitrate ~128kbps if mutagen unavailable.
    try:
        from mutagen.mp3 import MP3  # type: ignore

        return float(MP3(path).info.length)
    except Exception:  # noqa: BLE001
        size = path.stat().st_size
        return max(0.4, size * 8 / 128000)


async def fill_book(
    book_dir: Path,
    *,
    voice_en: str,
    voice_zh: str,
    concurrency: int,
) -> dict:
    book_path = book_dir / "book.json"
    detail = json.loads(book_path.read_text(encoding="utf-8"))
    pages = detail.get("pages") or []
    sem = asyncio.Semaphore(max(1, concurrency))
    jobs: list[tuple[int, str, str, Path]] = []

    audio_dir = book_dir / "assets" / "audio"
    audio_dir.mkdir(parents=True, exist_ok=True)

    for i, page in enumerate(pages):
        if not isinstance(page, dict):
            continue
        idx = int(page.get("index") or (i + 1))
        en = str(page.get("enText") or "").strip()
        zh = str(page.get("zhText") or "").strip()
        en_rel = str(page.get("englishAudio") or "").strip()
        zh_rel = str(page.get("chineseAudio") or "").strip()
        if en and (not en_rel or not (book_dir / en_rel).is_file()):
            dest = audio_dir / f"page-{idx:03d}-en.mp3"
            jobs.append((i, "en", en, dest))
        if zh and zh not in {"（待译）", "(pending)"} and (
            not zh_rel or not (book_dir / zh_rel).is_file()
        ):
            dest = audio_dir / f"page-{idx:03d}-zh.mp3"
            jobs.append((i, "zh", zh, dest))

    filled = 0
    errors = 0

    async def one(job: tuple[int, str, str, Path]) -> None:
        nonlocal filled, errors
        page_i, lang, text, dest = job
        async with sem:
            voice = voice_en if lang == "en" else voice_zh
            try:
                await _synth(text, voice, dest)
            except Exception as exc:  # noqa: BLE001
                errors += 1
                print(
                    f"  page-fail {book_dir.name} p{page_i+1}/{lang} {type(exc).__name__}:{exc}",
                    flush=True,
                )
                return
            page = pages[page_i]
            rel = dest.relative_to(book_dir).as_posix()
            if lang == "en":
                page["englishAudio"] = rel
                page["audioSource"] = "tts"
                page["wordTimings"] = _approx_timings(text, _mp3_duration_sec(dest))
            else:
                page["chineseAudio"] = rel
            filled += 1

    await asyncio.gather(*(one(j) for j in jobs))
    detail["pages"] = pages
    detail["audio_pipeline_version"] = "edge-tts-fill-1"
    detail["voices"] = {"en": voice_en, "zh": voice_zh}
    if not detail.get("cover"):
        for cand in ("cover.jpg", "assets/page-001.jpg", "assets/cover.jpg"):
            if (book_dir / cand).is_file():
                detail["cover"] = cand
                break
    book_path.write_text(json.dumps(detail, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {
        "book_id": detail.get("book_id") or book_dir.name,
        "filled": filled,
        "errors": errors,
        "jobs": len(jobs),
    }


async def main_async(args: argparse.Namespace) -> int:
    roots = [Path(p) for p in args.book_dir]
    if args.list_file:
        roots.extend(Path(line.strip()) for line in Path(args.list_file).read_text(encoding="utf-8").splitlines() if line.strip())
    ok = fail = 0
    for book_dir in roots:
        if not (book_dir / "book.json").is_file():
            print(f"skip-missing {book_dir}", flush=True)
            fail += 1
            continue
        try:
            result = await fill_book(
                book_dir,
                voice_en=args.voice_en,
                voice_zh=args.voice_zh,
                concurrency=args.concurrency,
            )
            print(
                f"ok {result['book_id']} filled={result['filled']}/"
                f"{result['jobs']} errors={result['errors']}",
                flush=True,
            )
            if result["filled"] > 0:
                ok += 1
            else:
                fail += 1
        except Exception as exc:  # noqa: BLE001
            print(f"FAIL {book_dir.name} {type(exc).__name__}:{exc}", flush=True)
            fail += 1
    print(f"finished ok={ok} fail={fail}", flush=True)
    return 0 if fail == 0 else 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--book-dir", action="append", default=[], help="TapBook directory")
    parser.add_argument("--list-file", default="", help="File with one book dir path per line")
    parser.add_argument("--voice-en", default="en-GB-SoniaNeural")
    parser.add_argument("--voice-zh", default="zh-CN-XiaoxiaoNeural")
    parser.add_argument("--concurrency", type=int, default=2)
    args = parser.parse_args()
    if not args.book_dir and not args.list_file:
        parser.error("provide --book-dir and/or --list-file")
    raise SystemExit(asyncio.run(main_async(args)))


if __name__ == "__main__":
    main()
