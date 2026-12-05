#!/usr/bin/env python3
"""Smart English .srt extraction for word_clips coverage.

Coverage fallback (not instant App UX):
  1. Platform EN captions via yt-dlp (``--engine ytdlp`` / ``auto``).
  2. Embedded EN stream (FFmpeg) and optional VEA **subtitle-only** cascade
     (``--engine vea`` or ``--via-vea``) — B站 API / 内嵌 / OCR / FunASR.
  3. If still missing and audio is English → local GPU ASR on the 5060 Ti
     (``--engine whisperx|faster-whisper`` or ``auto`` + ``--asr-fallback``).
  4. Feed ``srt_to_seeds.py`` / ``index_oss_samples.py`` → word_clip_store.

Scope LOCK — 只用增强字幕提取；不做镜头评分:
  ❌ Never runs VEA ``pipeline_enhanced.py`` / ``ai_analyzer.py`` / scene_scores /
     best_shots / aesthetic grading. VEA is wired **only** for subtitle scripts
     via ``extract_subs_vea_adapter.py``.

ASR is **slow** and runs on the developer GPU PC — not ECS, never in the APK.
API keys stay off device; media stays on OSS.

Examples:
  # auto: platform → embedded → ASR if needed
  python tools/word_clips/extract_en_srt_smart.py \\
    --input tools/word_clips/cache/samples/bob/E9BjdlSaU10.mp4 \\
    --out tools/word_clips/cache/samples/bob/E9BjdlSaU10.en.srt \\
    --engine auto --asr-fallback

  # Force platform captions only
  python tools/word_clips/extract_en_srt_smart.py \\
    --url 'https://www.youtube.com/watch?v=xxxx' \\
    --workdir tools/word_clips/cache/samples/misc --engine ytdlp

  # VEA subtitle path only (no scoring; needs checkout for B站/OCR/FunASR)
  python tools/word_clips/extract_en_srt_smart.py \\
    --input clip.mp4 --out clip.srt --engine vea --via-vea \\
    --url 'https://www.bilibili.com/video/BVxxx'

  # WhisperX ASR on 5060 Ti
  python tools/word_clips/extract_en_srt_smart.py \\
    --input clip.mp4 --engine whisperx --asr-fallback --device cuda

  # Dry-run (safe on Mac without NVIDIA)
  python tools/word_clips/extract_en_srt_smart.py \\
    --input clip.mp4 --out clip.en.srt --dry-run --engine auto --asr-fallback
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

_TOOLS = Path(__file__).resolve().parent
_REPO = _TOOLS.parents[1]
_DEFAULT_YTDLP = _TOOLS / ".venv" / "bin" / "yt-dlp"

# Reuse VEA subtitle-only adapter helpers when present.
try:
    from extract_subs_vea_adapter import extract_embedded, extract_via_vea  # type: ignore
except ImportError:  # pragma: no cover
    extract_embedded = None  # type: ignore
    extract_via_vea = None  # type: ignore

_ASR_ENGINES = frozenset({"whisperx", "faster-whisper"})
_EXTRACT_ENGINES = frozenset({"auto", "ytdlp", "vea", "whisperx", "faster-whisper"})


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
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(parts).rstrip() + "\n", encoding="utf-8")


def _srt_ok(path: Path | None) -> bool:
    return bool(path and path.is_file() and path.stat().st_size > 40)


def _guess_id(url: str | None, media: Path | None, out: Path | None) -> str:
    if url:
        m = re.search(r"(?:v=|youtu\.be/|/shorts/)([\w-]{6,})", url)
        if m:
            return m.group(1)
        m = re.search(r"(BV[a-zA-Z0-9]{10})", url)
        if m:
            return m.group(1)
        m = re.search(r"/video/(\d+)", url)
        if m:
            return m.group(1)
    if media:
        stem = media.stem
        # Strip yt-dlp format suffixes like .f398
        stem = re.sub(r"\.f\d+$", "", stem)
        return stem
    if out:
        name = out.name
        for suf in (".en.srt", ".en-US.srt", ".srt"):
            if name.endswith(suf):
                return name[: -len(suf)]
        return out.stem
    return "clip"


def _normalize_en_candidates(workdir: Path, vid: str) -> Path | None:
    """Pick best EN srt under workdir and copy to {vid}.en.srt."""
    candidates = [
        workdir / f"{vid}.en.srt",
        workdir / f"{vid}.en-US.srt",
        workdir / f"{vid}.en-GB.srt",
    ]
    candidates.extend(sorted(workdir.glob(f"{vid}.en*.srt")))
    chosen: Path | None = None
    for cand in candidates:
        if not _srt_ok(cand):
            continue
        name = cand.name.lower()
        if "en-en" in name or "en-orig" in name:
            continue
        chosen = cand
        break
    if chosen is None:
        for cand in candidates:
            if _srt_ok(cand):
                chosen = cand
                break
    if chosen is None:
        return None
    target = workdir / f"{vid}.en.srt"
    if chosen.resolve() != target.resolve():
        target.write_bytes(chosen.read_bytes())
    return target if _srt_ok(target) else None


def _resolve_ytdlp(explicit: Path | None) -> Path | None:
    if explicit and explicit.is_file():
        return explicit
    if _DEFAULT_YTDLP.is_file():
        return _DEFAULT_YTDLP
    which = shutil.which("yt-dlp")
    return Path(which) if which else None


def try_platform_en_subs(
    *,
    url: str,
    workdir: Path,
    vid: str,
    ytdlp: Path,
    proxy: str | None,
    write_auto: bool,
    dry_run: bool,
) -> dict:
    """Download EN captions only (no video) via yt-dlp."""
    workdir.mkdir(parents=True, exist_ok=True)
    outtmpl = str(workdir / f"{vid}.%(ext)s")
    cmd = [
        str(ytdlp),
        "--no-playlist",
        "--skip-download",
        "--write-subs",
        "--sub-langs",
        "en,en-US,en-GB",
        "--convert-subs",
        "srt",
        "-o",
        outtmpl,
        url,
    ]
    if write_auto:
        cmd.insert(cmd.index("--write-subs") + 1, "--write-auto-subs")
    if proxy:
        cmd[1:1] = ["--proxy", proxy]
    if dry_run:
        return {
            "ok": False,
            "mode": "platform_en",
            "dry_run": True,
            "would_run": cmd,
            "hint": "Would request platform EN/en-US captions via yt-dlp",
        }
    env = os.environ.copy()
    if proxy:
        env.setdefault("https_proxy", proxy)
        env.setdefault("http_proxy", proxy)
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=180,
            env=env,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "mode": "platform_en", "error": "yt-dlp timeout"}
    except Exception as exc:  # noqa: BLE001
        return {"ok": False, "mode": "platform_en", "error": str(exc)}

    en = _normalize_en_candidates(workdir, vid)
    if en:
        return {
            "ok": True,
            "mode": "platform_en",
            "out": str(en),
            "ytdlp_rc": proc.returncode,
        }
    return {
        "ok": False,
        "mode": "platform_en",
        "error": "no EN .srt from platform",
        "log_tail": ((proc.stderr or "") + (proc.stdout or ""))[-500:],
        "ytdlp_rc": proc.returncode,
    }


def try_download_media(
    *,
    url: str,
    workdir: Path,
    vid: str,
    ytdlp: Path,
    proxy: str | None,
    dry_run: bool,
) -> dict:
    """Download bestaudio/video so ASR has a local file."""
    workdir.mkdir(parents=True, exist_ok=True)
    # Prefer audio-only for ASR speed; fall back to merged mp4.
    outtmpl = str(workdir / f"{vid}.%(ext)s")
    cmd = [
        str(ytdlp),
        "--no-playlist",
        "-f",
        "bestaudio/best[height<=720]",
        "--merge-output-format",
        "mp4",
        "-o",
        outtmpl,
        url,
    ]
    if proxy:
        cmd[1:1] = ["--proxy", proxy]
    if dry_run:
        return {
            "ok": False,
            "mode": "download_media",
            "dry_run": True,
            "would_run": cmd,
        }
    env = os.environ.copy()
    if proxy:
        env.setdefault("https_proxy", proxy)
        env.setdefault("http_proxy", proxy)
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=600, env=env)
    except Exception as exc:  # noqa: BLE001
        return {"ok": False, "mode": "download_media", "error": str(exc)}

    for ext in (".m4a", ".webm", ".mp3", ".opus", ".mp4", ".mkv", ".wav"):
        cand = workdir / f"{vid}{ext}"
        if cand.is_file() and cand.stat().st_size > 10_000:
            return {"ok": True, "mode": "download_media", "path": str(cand)}
    # yt-dlp may leave format-suffixed names
    for cand in sorted(workdir.glob(f"{vid}.*")):
        if cand.suffix.lower() in {".m4a", ".webm", ".mp3", ".opus", ".mp4", ".mkv", ".wav"}:
            if cand.stat().st_size > 10_000:
                return {"ok": True, "mode": "download_media", "path": str(cand)}
    return {
        "ok": False,
        "mode": "download_media",
        "error": "media missing after yt-dlp",
        "log_tail": ((proc.stderr or "") + (proc.stdout or ""))[-400:],
    }


def extract_audio_wav(media: Path, wav: Path, *, max_seconds: float | None = None) -> None:
    cmd = ["ffmpeg", "-y", "-i", str(media), "-ac", "1", "-ar", "16000"]
    if max_seconds and max_seconds > 0:
        cmd += ["-t", str(max_seconds)]
    cmd += [str(wav)]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=600)
    if proc.returncode != 0 or not wav.is_file():
        raise RuntimeError(
            (proc.stderr or proc.stdout or "ffmpeg audio extract failed")[-400:]
        )


def _detect_device(requested: str) -> tuple[str, str]:
    """Return (device, note). Prefer CUDA when available."""
    req = (requested or "auto").strip().lower()
    cuda = False
    try:
        import torch

        cuda = bool(torch.cuda.is_available())
    except ImportError:
        cuda = False
    if req == "auto":
        return ("cuda" if cuda else "cpu"), (
            "CUDA available" if cuda else "no CUDA (Mac/CPU) — run ASR on 5060 Ti GPU box"
        )
    if req == "cuda" and not cuda:
        return "cpu", "requested cuda but unavailable → cpu"
    return req, f"device={req}"


def asr_transcribe(
    media: Path,
    *,
    model_name: str,
    device: str,
    language: str,
    engine: str,
    max_seconds: float | None,
    dry_run: bool,
) -> dict:
    """Run WhisperX or faster-whisper → cue list."""
    resolved, note = _detect_device(device)
    plan = {
        "mode": "asr",
        "engine": engine,
        "model": model_name,
        "device_requested": device,
        "device_resolved": resolved,
        "device_note": note,
        "media": str(media),
        "language": language,
    }
    if dry_run:
        plan["ok"] = False
        plan["dry_run"] = True
        plan["would"] = (
            f"ffmpeg extract audio → {engine} ({model_name}) on {resolved} → .en.srt"
        )
        if resolved != "cuda":
            plan["hint"] = (
                "This Mac has no NVIDIA CUDA. Run the same command on the "
                "Windows/Linux box with RTX 5060 Ti for real ASR coverage."
            )
        return plan

    if resolved != "cuda" and device.strip().lower() == "cuda":
        return {
            **plan,
            "ok": False,
            "error": (
                "CUDA required for --device cuda but not available. "
                "Use the 5060 Ti GPU PC (see docs/WORD_CLIP_MEDIA.md)."
            ),
        }

    with tempfile.TemporaryDirectory(prefix="wordclips-asr-") as tmp:
        wav = Path(tmp) / "audio.wav"
        extract_audio_wav(media, wav, max_seconds=max_seconds)
        cues: list[tuple[float, float, str]] = []
        used_engine = engine

        if engine in {"auto", "whisperx"}:
            try:
                cues = _asr_whisperx(wav, model_name=model_name, device=resolved, language=language)
                used_engine = "whisperx"
            except Exception as exc:  # noqa: BLE001
                if engine == "whisperx":
                    return {**plan, "ok": False, "error": f"whisperx failed: {exc}"}
                # auto → try faster-whisper
                try:
                    cues = _asr_faster_whisper(
                        wav, model_name=model_name, device=resolved, language=language
                    )
                    used_engine = "faster-whisper"
                    plan["whisperx_error"] = str(exc)
                except Exception as exc2:  # noqa: BLE001
                    return {
                        **plan,
                        "ok": False,
                        "error": f"whisperx+faster-whisper failed: {exc}; {exc2}",
                    }
        else:
            try:
                cues = _asr_faster_whisper(
                    wav, model_name=model_name, device=resolved, language=language
                )
                used_engine = "faster-whisper"
            except Exception as exc:  # noqa: BLE001
                return {**plan, "ok": False, "error": f"faster-whisper failed: {exc}"}

    if not cues:
        return {**plan, "ok": False, "engine": used_engine, "error": "empty transcription"}
    return {
        **plan,
        "ok": True,
        "engine": used_engine,
        "cues": cues,
        "cue_count": len(cues),
    }


def _asr_whisperx(
    wav: Path, *, model_name: str, device: str, language: str
) -> list[tuple[float, float, str]]:
    import whisperx  # type: ignore

    compute = "float16" if device == "cuda" else "int8"
    # whisperx model names: tiny/base/small/medium/large-v2 …
    # Allow small.en → small with language=en
    wx_model = model_name
    if wx_model.endswith(".en"):
        wx_model = wx_model[: -len(".en")]
    model = whisperx.load_model(wx_model, device, compute_type=compute, language=language)
    audio_arr = whisperx.load_audio(str(wav))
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
    cues: list[tuple[float, float, str]] = []
    for seg in aligned.get("segments") or []:
        text = str(seg.get("text") or "").strip()
        if not text:
            continue
        cues.append((float(seg["start"]), float(seg["end"]), text))
    return cues


def _asr_faster_whisper(
    wav: Path, *, model_name: str, device: str, language: str
) -> list[tuple[float, float, str]]:
    from faster_whisper import WhisperModel

    compute = "float16" if device == "cuda" else "int8"
    recognizer = WhisperModel(model_name, device=device, compute_type=compute)
    segments, _ = recognizer.transcribe(
        str(wav), language=language, vad_filter=True, beam_size=5
    )
    cues: list[tuple[float, float, str]] = []
    for seg in segments:
        text = (seg.text or "").strip()
        if not text:
            continue
        cues.append((float(seg.start), float(seg.end), text))
    return cues


def extract_en_srt(
    *,
    input_path: Path | None,
    url: str | None,
    out: Path,
    workdir: Path | None,
    asr_fallback: bool,
    write_auto: bool,
    model_name: str,
    device: str,
    engine: str,
    ytdlp: Path | None,
    proxy: str | None,
    max_asr_seconds: float | None,
    dry_run: bool,
    skip_embedded: bool,
    via_vea: bool = False,
    allow_ocr: bool = False,
    allow_funasr: bool = False,
) -> dict:
    attempts: list[dict] = []
    engine = (engine or "auto").strip().lower()
    if engine not in _EXTRACT_ENGINES:
        return {
            "ok": False,
            "error": f"unknown --engine {engine!r}; choose from {sorted(_EXTRACT_ENGINES)}",
            "attempts": attempts,
            "scoring_excluded": True,
        }

    media = input_path.expanduser().resolve() if input_path else None
    if media and not media.is_file():
        return {"ok": False, "error": f"input not found: {media}", "attempts": attempts}

    vid = _guess_id(url, media, out)
    wd = (workdir or (media.parent if media else out.parent)).expanduser().resolve()
    wd.mkdir(parents=True, exist_ok=True)
    out = out.expanduser().resolve()

    want_platform = engine in {"auto", "ytdlp"}
    want_embedded = engine in {"auto", "vea"} and not skip_embedded
    want_vea = engine == "vea" or (engine == "auto" and via_vea)
    force_asr = engine in _ASR_ENGINES
    want_asr = force_asr or (engine == "auto" and asr_fallback)
    asr_backend = engine if force_asr else "auto"

    # 0) Already have EN srt at destination or beside media
    if _srt_ok(out) and not dry_run:
        return {
            "ok": True,
            "mode": "existing",
            "out": str(out),
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
        }
    side = _normalize_en_candidates(wd, vid)
    if side and not dry_run and not force_asr:
        if side.resolve() != out.resolve():
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(side.read_bytes())
        return {
            "ok": True,
            "mode": "existing_workdir",
            "out": str(out),
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
        }

    ytdlp_bin = _resolve_ytdlp(ytdlp)

    # 1) Platform EN captions (yt-dlp)
    if want_platform and url and ytdlp_bin:
        r = try_platform_en_subs(
            url=url,
            workdir=wd,
            vid=vid,
            ytdlp=ytdlp_bin,
            proxy=proxy,
            write_auto=write_auto,
            dry_run=dry_run,
        )
        attempts.append({k: v for k, v in r.items() if k != "would_run" or dry_run})
        if r.get("ok") and not dry_run:
            src = Path(str(r["out"]))
            if src.resolve() != out.resolve():
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_bytes(src.read_bytes())
            return {
                "ok": True,
                "mode": "platform_en",
                "engine": "ytdlp",
                "out": str(out),
                "id": vid,
                "attempts": attempts,
                "scoring_excluded": True,
            }
        if dry_run and r.get("dry_run"):
            pass
    elif want_platform and url and not ytdlp_bin:
        attempts.append({"ok": False, "mode": "platform_en", "error": "yt-dlp not found"})
    elif engine == "ytdlp" and not url:
        return {
            "ok": False,
            "error": "--engine ytdlp requires --url",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
        }

    if engine == "ytdlp":
        return {
            "ok": False,
            "dry_run": bool(dry_run),
            "error": "no EN .srt from platform (yt-dlp only)",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
            "hint": "Try --engine auto --asr-fallback on 5060 Ti, or --engine vea for Bilibili.",
        }

    # 2) Embedded subtitle stream (local media) — also used by --engine vea
    if want_embedded and media and extract_embedded is not None:
        if dry_run:
            attempts.append(
                {
                    "ok": False,
                    "mode": "embedded",
                    "dry_run": True,
                    "would": f"ffmpeg -map 0:s:? → {out}",
                }
            )
        else:
            r = extract_embedded(media, out, lang_prefer="en")
            attempts.append(r)
            if r.get("ok"):
                return {
                    "ok": True,
                    "mode": "embedded",
                    "engine": "vea" if engine == "vea" else "embedded",
                    "out": str(out),
                    "id": vid,
                    "attempts": attempts,
                    "scoring_excluded": True,
                }

    # 2b) Optional VEA subtitle-only handoff (never scoring)
    if want_vea:
        if dry_run:
            attempts.append(
                {
                    "ok": False,
                    "mode": "vea_subtitle",
                    "dry_run": True,
                    "scoring_excluded": True,
                    "would": (
                        "extract_subs_vea_adapter.extract_via_vea "
                        "(fetch_bilibili_subtitle / extract_subtitle_funasr only; "
                        "NO pipeline_enhanced / ai_analyzer / scene_scores)"
                    ),
                }
            )
        elif extract_via_vea is None:
            attempts.append(
                {
                    "ok": False,
                    "mode": "vea_subtitle",
                    "error": "extract_subs_vea_adapter not importable",
                    "scoring_excluded": True,
                }
            )
        elif media is None and not (url and ("bilibili.com" in url.lower() or "b23.tv" in url.lower())):
            attempts.append(
                {
                    "ok": False,
                    "mode": "vea_subtitle",
                    "error": "VEA subtitle path needs --input media (or Bilibili --url for API)",
                    "scoring_excluded": True,
                }
            )
        else:
            vea_media = media or (wd / f"{vid}.mp4")
            r = extract_via_vea(
                vea_media,
                out,
                url=url or "",
                allow_ocr=allow_ocr,
                allow_funasr=allow_funasr,
            )
            r = {**r, "scoring_excluded": True}
            attempts.append(r)
            if r.get("ok"):
                return {
                    "ok": True,
                    "mode": r.get("mode") or "vea_subtitle",
                    "engine": "vea",
                    "out": str(out),
                    "id": vid,
                    "attempts": attempts,
                    "scoring_excluded": True,
                }

    if engine == "vea":
        return {
            "ok": False,
            "dry_run": bool(dry_run),
            "error": "VEA subtitle extraction failed (scoring never attempted)",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
            "hint": (
                "Clone VEA to tools/vendor/video-expert-analyzer for Bilibili/OCR/FunASR, "
                "or use --engine auto --asr-fallback (WhisperX) for English coverage."
            ),
        }

    # 3) ASR fallback (WhisperX / faster-whisper) — enhanced EN extractor when VEA N/A
    if not want_asr:
        return {
            "ok": False,
            "dry_run": bool(dry_run),
            "error": "no EN .srt (ASR disabled; pass --asr-fallback or --engine whisperx)",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
            "hint": (
                "Re-run with --asr-fallback on the 5060 Ti GPU PC, "
                "or obtain platform EN captions / --engine vea for Bilibili."
            ),
        }

    # Need local media for ASR
    if media is None and url and ytdlp_bin:
        dl = try_download_media(
            url=url, workdir=wd, vid=vid, ytdlp=ytdlp_bin, proxy=proxy, dry_run=dry_run
        )
        attempts.append({k: v for k, v in dl.items() if k != "would_run" or dry_run})
        if dl.get("ok") and not dry_run:
            media = Path(str(dl["path"]))
        elif dry_run:
            media = wd / f"{vid}.mp4"  # placeholder for plan text
        else:
            return {
                "ok": False,
                "error": "ASR needs local media; download failed",
                "id": vid,
                "attempts": attempts,
                "scoring_excluded": True,
            }

    if media is None:
        return {
            "ok": False,
            "error": "ASR needs --input media or successful --url download",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
        }

    asr = asr_transcribe(
        media,
        model_name=model_name,
        device=device,
        language="en",
        engine=asr_backend,
        max_seconds=max_asr_seconds,
        dry_run=dry_run,
    )
    # Don't dump cues into JSON summary
    summary = {k: v for k, v in asr.items() if k != "cues"}
    attempts.append(summary)
    if dry_run:
        coverage = []
        if want_platform:
            coverage.append("platform EN (yt-dlp)")
        if want_embedded:
            coverage.append("embedded EN stream")
        if want_vea:
            coverage.append("VEA subtitle-only (no scoring)")
        coverage.append(f"ASR {asr_backend}/{model_name} on GPU → .en.srt")
        coverage.append("srt_to_seeds / index_oss_samples → word_clip_store")
        return {
            "ok": False,
            "dry_run": True,
            "id": vid,
            "planned_out": str(out),
            "engine": engine,
            "coverage_path": coverage,
            "attempts": attempts,
            "scoring_excluded": True,
            "note": asr.get("hint") or asr.get("device_note"),
        }

    if not asr.get("ok"):
        return {
            "ok": False,
            "error": asr.get("error") or "ASR failed",
            "id": vid,
            "attempts": attempts,
            "scoring_excluded": True,
        }

    cues = asr["cues"]
    _write_srt(cues, out)
    # Also place canonical {vid}.en.srt in workdir when different
    canon = wd / f"{vid}.en.srt"
    if canon.resolve() != out.resolve():
        canon.write_bytes(out.read_bytes())
    return {
        "ok": True,
        "mode": "asr",
        "engine": asr.get("engine"),
        "model": model_name,
        "device": asr.get("device_resolved"),
        "cue_count": len(cues),
        "out": str(out),
        "id": vid,
        "attempts": attempts,
        "scoring_excluded": True,
        "next": (
            f"python tools/word_clips/srt_to_seeds.py --srt {out} "
            f"--video-id {vid} --video-url misc/word_clips/samples/{vid}.mp4 "
            f"-o media/word_clips/asr_seeds.jsonl"
        ),
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--input", type=Path, help="Local video/audio path")
    src.add_argument("--url", help="YouTube / Bilibili URL")
    ap.add_argument(
        "--out",
        type=Path,
        default=None,
        help="Output .en.srt (default: beside input or workdir/{id}.en.srt)",
    )
    ap.add_argument(
        "--workdir",
        type=Path,
        default=None,
        help="Working directory for yt-dlp artifacts (default: input parent)",
    )
    ap.add_argument(
        "--asr-fallback",
        action="store_true",
        help="If platform/embedded/VEA EN missing, run local Whisper ASR (GPU PC)",
    )
    ap.add_argument(
        "--no-asr",
        action="store_true",
        help="Never run ASR (platform + embedded + optional VEA only)",
    )
    ap.add_argument(
        "--model",
        default="small.en",
        help="Whisper model (faster-whisper name; WhisperX strips .en)",
    )
    ap.add_argument(
        "--device",
        default="auto",
        help="auto|cuda|cpu — prefer cuda on 5060 Ti",
    )
    ap.add_argument(
        "--engine",
        choices=("auto", "ytdlp", "vea", "whisperx", "faster-whisper"),
        default="auto",
        help=(
            "Extractor: auto=platform→embedded→(optional VEA)→ASR; "
            "ytdlp=platform only; vea=subtitle-only VEA path (NO scoring); "
            "whisperx|faster-whisper=force GPU ASR"
        ),
    )
    ap.add_argument(
        "--via-vea",
        action="store_true",
        help="In --engine auto, also try VEA subtitle scripts (never scoring)",
    )
    ap.add_argument(
        "--allow-ocr",
        action="store_true",
        help="With --via-vea / --engine vea: permit RapidOCR burned-in tier",
    )
    ap.add_argument(
        "--allow-funasr",
        action="store_true",
        help="With --via-vea / --engine vea: permit FunASR zh tier (not for EN Bob/Volka)",
    )
    ap.add_argument("--write-auto-subs", action="store_true", help="Also allow yt-dlp auto EN")
    ap.add_argument("--skip-embedded", action="store_true")
    ap.add_argument("--ytdlp", type=Path, default=None)
    ap.add_argument(
        "--proxy",
        default=os.environ.get("https_proxy") or os.environ.get("HTTPS_PROXY") or "",
    )
    ap.add_argument(
        "--max-asr-seconds",
        type=float,
        default=None,
        help="Optional cap for smoke tests (ffmpeg -t)",
    )
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="Print planned branches without network/ASR (works on Mac)",
    )
    args = ap.parse_args(argv)

    asr_fallback = bool(args.asr_fallback) and not bool(args.no_asr)
    if args.no_asr:
        asr_fallback = False
    # Force-ASR engines imply asr_fallback
    if args.engine in _ASR_ENGINES:
        asr_fallback = True

    media = args.input
    url = (args.url or "").strip() or None
    vid = _guess_id(url, media, args.out)
    if args.out:
        out = args.out
    elif media:
        stem = re.sub(r"\.f\d+$", "", media.stem)
        out = media.parent / f"{stem}.en.srt"
    else:
        wd = args.workdir or (_TOOLS / "cache" / "samples" / "misc")
        out = Path(wd) / f"{vid}.en.srt"

    result = extract_en_srt(
        input_path=media,
        url=url,
        out=out,
        workdir=args.workdir,
        asr_fallback=asr_fallback,
        write_auto=bool(args.write_auto_subs),
        model_name=args.model,
        device=args.device,
        engine=args.engine,
        ytdlp=args.ytdlp,
        proxy=args.proxy or None,
        max_asr_seconds=args.max_asr_seconds,
        dry_run=bool(args.dry_run),
        skip_embedded=bool(args.skip_embedded),
        via_vea=bool(args.via_vea) or args.engine == "vea",
        allow_ocr=bool(args.allow_ocr),
        allow_funasr=bool(args.allow_funasr),
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    if result.get("dry_run"):
        return 0
    return 0 if result.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
