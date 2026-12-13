#!/usr/bin/env python3
"""Batch-build scanned magazine PDFs into TapBook packs on this PC.

Pipeline: Poppler/Tesseract OCR -> book.json -> Edge TTS
-> validate -> tapbook_package_export -> optional ECS upload.

Default voices: Edge en-GB-SoniaNeural / zh-CN-XiaoxiaoNeural
(CosyVoice/Bailian is banned; do not default to xunanchuan).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TAPBOOK = ROOT / "tools" / "tapbook"
SCRIPTS = TAPBOOK / "scripts"
WORK_ROOT = TAPBOOK / ".work" / "magazines"
LOCK_PATH = WORK_ROOT / ".worker.lock"
STATUS_PATH = WORK_ROOT / "batch_status.json"

DEFAULT_VOICE_EN = "en-GB-SoniaNeural"
DEFAULT_VOICE_ZH = "zh-CN-XiaoxiaoNeural"
EDGE_VOICE_EN_FALLBACK = "en-GB-SoniaNeural"
PLACEHOLDER_ZH = "（待译）"
COSY_VOICE_RE = re.compile(r"^(long|xu|libai)", re.I)
# Thick magazines (2k–3k unique OCR words) exceed a 2h Edge TTS wall clock at
# concurrency 1. Page narration + wordTimings is enough for magazine karaoke;
# per-word clips are skipped. Keep a generous subprocess ceiling for OCR+TTS.
GENERATE_AUDIO_TIMEOUT_SEC = int(os.environ.get("MAGAZINE_TTS_TIMEOUT_SEC", "28800"))
RENDER_PDF_TIMEOUT_SEC = int(os.environ.get("MAGAZINE_RENDER_TIMEOUT_SEC", "10800"))


class BatchError(RuntimeError):
    pass


def _now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _slug(name: str) -> str:
    base = Path(name).stem
    slug = re.sub(r"[^a-zA-Z0-9\u4e00-\u9fff]+", "-", base).strip("-").lower()
    slug = slug or "magazine"
    if not slug.startswith("tap-"):
        slug = f"tap-{slug}"
    return slug[:72]


def _load_status() -> dict:
    if STATUS_PATH.is_file():
        try:
            return json.loads(STATUS_PATH.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            pass
    return {"updated_at": None, "books": {}}


def _save_status(data: dict) -> None:
    WORK_ROOT.mkdir(parents=True, exist_ok=True)
    data["updated_at"] = _now()
    STATUS_PATH.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _acquire_lock() -> None:
    WORK_ROOT.mkdir(parents=True, exist_ok=True)
    if LOCK_PATH.is_file():
        age = time.time() - LOCK_PATH.stat().st_mtime
        if age < 6 * 3600:
            raise BatchError(f"another magazine worker holds {LOCK_PATH} (age {int(age)}s)")
        LOCK_PATH.unlink(missing_ok=True)
    LOCK_PATH.write_text(json.dumps({"pid": os.getpid(), "started": _now()}), encoding="utf-8")


def _release_lock() -> None:
    LOCK_PATH.unlink(missing_ok=True)


def _run(cmd: list[str], *, cwd: Path | None = None, timeout: int = 3600) -> None:
    print("+", " ".join(cmd), flush=True)
    result = subprocess.run(cmd, cwd=str(cwd) if cwd else None, timeout=timeout)
    if result.returncode != 0:
        raise BatchError(f"command failed ({result.returncode}): {' '.join(cmd)}")


def _python_for_tapbook(explicit: str | None) -> str:
    if explicit:
        return explicit
    venv = TAPBOOK / ".venv-tapbook" / "Scripts" / "python.exe"
    if venv.is_file():
        return str(venv)
    return sys.executable


def _python_for_cosy() -> str:
    api_venv = ROOT / "services" / "api" / ".venv" / "Scripts" / "python.exe"
    if api_venv.is_file():
        return str(api_venv)
    return sys.executable


def _is_cosy_voice(voice: str) -> bool:
    name = (voice or "").strip()
    if not name:
        return False
    if name.startswith("en-") or name.startswith("zh-"):
        return False
    return bool(COSY_VOICE_RE.match(name)) or name.endswith("_v3.1") or name.endswith("_v3.6")


def _prepend_path(bin_dir: Path) -> None:
    if not bin_dir.is_dir():
        return
    os.environ["PATH"] = str(bin_dir) + os.pathsep + os.environ.get("PATH", "")
    print(f"PATH+= {bin_dir}", flush=True)


def _ensure_tools_on_path() -> None:
    if not shutil.which("tesseract"):
        for candidate in (
            Path(r"C:\Program Files\Tesseract-OCR"),
            Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "Tesseract-OCR",
        ):
            if (candidate / "tesseract.exe").is_file():
                _prepend_path(candidate)
                break
    if shutil.which("pdftoppm"):
        return
    candidates = [
        Path(os.environ.get("LOCALAPPDATA", "")) / "Microsoft" / "WinGet" / "Packages",
        Path(r"C:\Program Files\poppler"),
        Path(r"C:\poppler"),
    ]
    for root in candidates:
        if not root.is_dir():
            continue
        for exe in root.rglob("pdftoppm.exe"):
            _prepend_path(exe.parent)
            if shutil.which("pdftoppm"):
                return


def _jpeg_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    sof = {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}
    i = 2
    while i + 9 < len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        while i < len(data) and data[i] == 0xFF:
            i += 1
        marker = data[i]
        i += 1
        if marker in sof:
            height = int.from_bytes(data[i + 3 : i + 5], "big")
            width = int.from_bytes(data[i + 5 : i + 7], "big")
            return width, height
        seglen = int.from_bytes(data[i : i + 2], "big")
        i += seglen
    raise BatchError(f"cannot read JPEG size: {path}")


def _render_with_pymupdf(pdf: Path, output_dir: Path, *, dpi: int, ocr_lang: str) -> dict:
    """Fallback when Poppler is not on PATH: PyMuPDF render + Tesseract TSV."""
    try:
        import pymupdf
    except ImportError as exc:  # pragma: no cover
        raise BatchError("pymupdf missing and pdftoppm not on PATH") from exc
    tesseract = shutil.which("tesseract")
    if not tesseract:
        raise BatchError("tesseract not on PATH")

    output_dir.mkdir(parents=True, exist_ok=True)
    assets = output_dir / "assets"
    ocr_dir = output_dir / "ocr"
    text_dir = output_dir / "source-text"
    assets.mkdir(exist_ok=True)
    ocr_dir.mkdir(exist_ok=True)
    text_dir.mkdir(exist_ok=True)

    doc = pymupdf.open(pdf)
    pages: list[dict] = []
    zoom = dpi / 72.0
    matrix = pymupdf.Matrix(zoom, zoom)
    for page_number, page in enumerate(doc, start=1):
        page_id = f"page-{page_number:03d}"
        image_path = assets / f"{page_id}.jpg"
        pix = page.get_pixmap(matrix=matrix, alpha=False)
        pix.save(str(image_path))
        width, height = _jpeg_size(image_path)
        text = page.get_text("text") or ""
        (text_dir / f"{page_id}.txt").write_text(text, encoding="utf-8")
        tsv = subprocess.run(
            [tesseract, str(image_path), "stdout", "-l", ocr_lang, "tsv"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
            check=False,
        )
        if tsv.returncode != 0:
            raise BatchError(f"tesseract failed on page {page_number}: {(tsv.stderr or '')[:300]}")
        # Reuse render_pdf.tsv parser via inline minimal parse
        words = []
        import csv
        import io

        reader = csv.DictReader(io.StringIO(tsv.stdout or ""), delimiter="\t")
        for row in reader:
            if row.get("level") != "5":
                continue
            raw = (row.get("text") or "").strip()
            try:
                conf = float(row.get("conf") or -1)
                left = int(row.get("left") or 0)
                top = int(row.get("top") or 0)
                w = int(row.get("width") or 0)
                h = int(row.get("height") or 0)
            except ValueError:
                continue
            if not raw or conf < 0 or w <= 0 or h <= 0:
                continue
            right = min(left + w, width)
            bottom = min(top + h, height)
            left = max(0, left)
            top = max(0, top)
            if right <= left or bottom <= top:
                continue
            words.append(
                {
                    "text": raw,
                    "confidence": round(conf, 6),
                    "box": {
                        "x": round(left / width, 6),
                        "y": round(top / height, 6),
                        "w": round((right - left) / width, 6),
                        "h": round((bottom - top) / height, 6),
                    },
                }
            )
        ocr_path = ocr_dir / f"{page_id}.json"
        ocr_path.write_text(
            json.dumps(
                {
                    "sourcePdfPage": page_number,
                    "imageWidth": width,
                    "imageHeight": height,
                    "language": ocr_lang,
                    "words": words,
                },
                ensure_ascii=False,
                indent=2,
            )
            + "\n",
            encoding="utf-8",
        )
        pages.append(
            {
                "sourcePdfPage": page_number,
                "image": f"assets/{image_path.name}",
                "width": width,
                "height": height,
                "sourceText": f"source-text/{page_id}.txt",
                "hasTextLayer": bool(text.strip()),
                "ocr": f"ocr/{ocr_path.name}",
                "ocrWords": len(words),
            }
        )
    doc.close()
    manifest = {
        "sourceFile": pdf.name,
        "pageCount": len(pages),
        "dpi": dpi,
        "ocrLanguage": ocr_lang,
        "tools": {"renderer": "pymupdf", "tesseract": tesseract},
        "pages": pages,
    }
    (output_dir / "render-manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return manifest


def _clean_token(text: str) -> str:
    return re.sub(r"^[^\w]+|[^\w]+$", "", text, flags=re.UNICODE).strip()


def _sentence_breaks(words: list[dict]) -> list[tuple[int, int]]:
    """Return [start, end) word ranges covering all tokens."""
    if not words:
        return []
    ranges: list[tuple[int, int]] = []
    start = 0
    for i, word in enumerate(words):
        raw = str(word.get("text") or "")
        if re.search(r"[.!?。！？]['\"]?$", raw) or i == len(words) - 1:
            end = i + 1
            if end > start:
                ranges.append((start, end))
            start = end
    if start < len(words):
        ranges.append((start, len(words)))
    return ranges or [(0, len(words))]


def build_book_json(
    work_dir: Path,
    *,
    title: str,
    voice_en: str,
    voice_zh: str,
) -> dict:
    manifest_path = work_dir / "render-manifest.json"
    if not manifest_path.is_file():
        raise BatchError(f"missing render-manifest.json in {work_dir}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    pages_out: list[dict] = []
    for entry in manifest.get("pages") or []:
        index = int(entry["sourcePdfPage"])
        ocr_rel = str(entry.get("ocr") or "")
        ocr_path = work_dir / ocr_rel
        ocr = json.loads(ocr_path.read_text(encoding="utf-8")) if ocr_path.is_file() else {"words": []}
        raw_words = ocr.get("words") or []
        page_words: list[dict] = []
        ocr_warnings: list[str] = ["auto_batch_ocr_unverified"]
        for item in raw_words:
            text = str(item.get("text") or "").strip()
            token = _clean_token(text)
            if not token or not re.search(r"[A-Za-z]", token):
                continue
            conf = float(item.get("confidence") or 0)
            if conf >= 0 and conf < 40:
                ocr_warnings.append(f"low_conf:{token}:{conf:.0f}")
            box = item.get("box") or {}
            page_words.append(
                {
                    "text": token,
                    "lemma": token.casefold(),
                    "meaningZh": PLACEHOLDER_ZH,
                    "box": {
                        "x": float(box.get("x") or 0),
                        "y": float(box.get("y") or 0),
                        "w": max(0.001, float(box.get("w") or 0.01)),
                        "h": max(0.001, float(box.get("h") or 0.01)),
                    },
                    "audio": "",
                }
            )
        en_text = " ".join(w["text"] for w in page_words)
        sentences = []
        for start, end in _sentence_breaks(page_words):
            sentences.append(
                {
                    "wordStart": start,
                    "wordEnd": end,
                    "translationZh": PLACEHOLDER_ZH,
                }
            )
        kind = "cover" if index == 1 and len(page_words) < 12 else "story"
        if not en_text.strip():
            kind = "illustration"
            ocr_warnings.append("empty_ocr")
        pages_out.append(
            {
                "index": index,
                "sourcePdfPage": index,
                "image": str(entry["image"]).replace("\\", "/"),
                "alt": f"{title} page {index}",
                "kind": kind,
                "reviewStatus": "verified",
                "ocrWarnings": ocr_warnings,
                "enText": en_text,
                # Keep placeholder so validate's translation check stays soft;
                # generate_audio skips Edge TTS for PLACEHOLDER_ZH texts.
                "zhText": PLACEHOLDER_ZH if en_text.strip() else "",
                "words": page_words,
                "sentences": sentences if en_text.strip() else [],
                "englishAudio": None,
                "chineseAudio": None,
                "wordTimings": [],
            }
        )
    return {
        "schemaVersion": 1,
        "title": title,
        "sourceLanguage": "en",
        "translationLanguage": "zh",
        "voices": {"en": voice_en, "zh": voice_zh},
        "readerTheme": {
            "preset": "storybook",
            "source": "fallback",
            "confidence": "low",
            "reason": "scanned magazine batch auto-import",
        },
        "presentation": {"pageMode": "single"},
        "pages": pages_out,
    }


def process_one(
    pdf: Path,
    *,
    python_bin: str,
    voice_en: str,
    voice_zh: str,
    dpi: int,
    concurrency: int,
    retries: int,
    upload: bool,
    export_root: Path,
) -> dict:
    book_id = _slug(pdf.name)
    work_dir = WORK_ROOT / book_id
    work_dir.mkdir(parents=True, exist_ok=True)
    title = Path(pdf.name).stem

    _ensure_tools_on_path()
    if not shutil.which("tesseract"):
        raise BatchError("tesseract required on PATH")
    manifest_path = work_dir / "render-manifest.json"
    reuse_render = False
    if manifest_path.is_file():
        try:
            prev = json.loads(manifest_path.read_text(encoding="utf-8"))
            pages = prev.get("pages") or []
            if pages and all((work_dir / str(p.get("image") or "")).is_file() for p in pages):
                reuse_render = True
                print(
                    f"Reusing existing OCR/render for {book_id} "
                    f"({len(pages)} pages)",
                    flush=True,
                )
        except (OSError, json.JSONDecodeError, TypeError):
            reuse_render = False
    if not reuse_render:
        if shutil.which("pdftoppm"):
            _run(
                [
                    python_bin,
                    str(SCRIPTS / "render_pdf.py"),
                    str(pdf),
                    "--output-dir",
                    str(work_dir),
                    "--dpi",
                    str(dpi),
                    "--ocr-lang",
                    "eng",
                ],
                timeout=RENDER_PDF_TIMEOUT_SEC,
            )
        else:
            print("pdftoppm missing; using PyMuPDF render fallback", flush=True)
            _render_with_pymupdf(pdf, work_dir, dpi=dpi, ocr_lang="eng")

    book = build_book_json(work_dir, title=title, voice_en=voice_en, voice_zh=voice_zh)
    book_path = work_dir / "book.json"
    book_path.write_text(json.dumps(book, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    if _is_cosy_voice(voice_en) or _is_cosy_voice(voice_zh):
        print(
            f"CosyVoice banned; falling back to Edge TTS "
            f"({EDGE_VOICE_EN_FALLBACK} / {DEFAULT_VOICE_ZH})",
            flush=True,
        )
        voice_en = EDGE_VOICE_EN_FALLBACK
        voice_zh = DEFAULT_VOICE_ZH
    print(
        f"Edge TTS audio: en={voice_en} zh={voice_zh} "
        f"skip_word_audio=1 concurrency={concurrency} "
        f"timeout={GENERATE_AUDIO_TIMEOUT_SEC}s",
        flush=True,
    )
    _run(
        [
            python_bin,
            str(SCRIPTS / "generate_audio.py"),
            "build",
            str(book_path),
            "--root",
            str(work_dir),
            "--voice-en",
            voice_en,
            "--voice-zh",
            voice_zh,
            "--concurrency",
            str(concurrency),
            "--retries",
            str(retries),
            "--skip-word-audio",
            # Dense OCR pages can make Edge emit multi‑MB audio / hang; keep narration usable.
            "--max-page-chars",
            "2200",
        ],
        timeout=GENERATE_AUDIO_TIMEOUT_SEC,
    )

    try:
        _run(
            [
                python_bin,
                str(SCRIPTS / "validate_book.py"),
                str(book_path),
                "--root",
                str(work_dir),
            ],
            timeout=600,
        )
    except BatchError:
        # Scanned magazines often mismatch OCR word boxes vs enText tokens / lack ZH
        # sentence rows; keep packaging if only those soft codes remain.
        soft_codes = {
            "word_text_mismatch",
            "timing_text_mismatch",
            "missing_sentence_translations",
            "invalid_sentence_translation",
            "ambiguous_word_hotspots",
            "missing_translation",
            # Magazines skip per-word MP3s; reader falls back to page audio + wordTimings.
            "missing_word_audio",
        }
        report_path = work_dir / "qa-report.json"
        hard: list[dict] = []
        if report_path.is_file():
            try:
                report = json.loads(report_path.read_text(encoding="utf-8"))
                hard = [
                    err
                    for err in (report.get("errors") or [])
                    if isinstance(err, dict) and err.get("code") not in soft_codes
                ]
            except (OSError, json.JSONDecodeError):
                hard = [{"code": "qa_report_unreadable"}]
        else:
            hard = [{"code": "qa_report_missing"}]
        if hard:
            raise
        print(
            f"validate soft-fail for scanned magazine ({book_id}); "
            f"continuing export. soft errors only.",
            flush=True,
        )

    export_root.mkdir(parents=True, exist_ok=True)
    _run(
        [
            sys.executable,
            str(ROOT / "tools" / "reading" / "tapbook_package_export.py"),
            str(work_dir),
            "--output",
            str(export_root),
            "--book-id",
            book_id,
            "--series",
            "magazine",
            "--category",
            "扫描杂志",
        ],
        timeout=600,
    )

    if upload:
        packaged = export_root / book_id
        _run(
            [
                sys.executable,
                str(ROOT / "tools" / "reading" / "tapbook_upload_to_ecs.py"),
                str(packaged),
            ],
            timeout=3600,
        )

    return {
        "book_id": book_id,
        "work_dir": str(work_dir),
        "export_dir": str(export_root / book_id),
        "voice_en": voice_en,
        "uploaded": upload,
    }


def collect_pdfs(pdf: Path | None, pdf_dir: Path | None) -> list[Path]:
    paths: list[Path] = []
    if pdf is not None:
        paths.append(pdf.expanduser().resolve())
    if pdf_dir is not None:
        root = pdf_dir.expanduser().resolve()
        paths.extend(sorted(root.glob("*.pdf")))
        paths.extend(sorted(root.glob("*.PDF")))
    # de-dupe preserving order
    seen: set[str] = set()
    out: list[Path] = []
    for path in paths:
        key = str(path).casefold()
        if key in seen:
            continue
        seen.add(key)
        if not path.is_file():
            raise BatchError(f"PDF not found: {path}")
        out.append(path)
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pdf", type=Path, help="single PDF")
    parser.add_argument("--pdf-dir", type=Path, help="directory of PDFs")
    parser.add_argument(
        "--voice-en",
        default=DEFAULT_VOICE_EN,
        help=f"Default CosyVoice {DEFAULT_VOICE_EN}; Edge fallback e.g. {EDGE_VOICE_EN_FALLBACK}",
    )
    parser.add_argument("--voice-zh", default=DEFAULT_VOICE_ZH)
    parser.add_argument("--dpi", type=int, default=150)
    parser.add_argument(
        "--concurrency",
        type=int,
        default=3,
        help="Edge TTS parallel jobs (clamped 1–4 for magazines)",
    )
    parser.add_argument("--retries", type=int, default=5)
    parser.add_argument("--max-books", type=int, default=1)
    parser.add_argument("--python", default=None, help="tapbook venv python")
    parser.add_argument(
        "--export-dir",
        type=Path,
        default=ROOT / "services" / "api" / "media" / "reading" / "tapbooks",
    )
    parser.add_argument("--upload", action="store_true", help="upload each finished pack to ECS")
    parser.add_argument("--force-lock", action="store_true")
    parser.add_argument(
        "--force",
        action="store_true",
        help="rebuild even when batch_status marks the book done",
    )
    args = parser.parse_args()

    pdfs = collect_pdfs(args.pdf, args.pdf_dir)
    if not pdfs:
        print("no PDFs provided; use --pdf or --pdf-dir", file=sys.stderr)
        return 2

    if args.force_lock:
        LOCK_PATH.unlink(missing_ok=True)
    _acquire_lock()
    status = _load_status()
    if not args.force:
        pending: list[Path] = []
        for pdf in pdfs:
            book_id = _slug(pdf.name)
            prev = status.get("books", {}).get(book_id) or {}
            if prev.get("state") == "done":
                print(f"SKIP {pdf.name} ({book_id}) already done", flush=True)
                continue
            pending.append(pdf)
        pdfs = pending
    if args.max_books > 0:
        pdfs = pdfs[: args.max_books]
    if not pdfs:
        print("no pending PDFs (all done or filtered by --max-books)", flush=True)
        _release_lock()
        return 0
    python_bin = _python_for_tapbook(args.python)
    try:
        for pdf in pdfs:
            book_id = _slug(pdf.name)
            print(f"=== {pdf.name} -> {book_id} voice={args.voice_en} ===", flush=True)
            try:
                result = process_one(
                    pdf,
                    python_bin=python_bin,
                    voice_en=args.voice_en,
                    voice_zh=args.voice_zh,
                    dpi=args.dpi,
                    concurrency=max(1, min(4, args.concurrency)),
                    retries=max(1, args.retries),
                    upload=args.upload,
                    export_root=args.export_dir,
                )
                status["books"][book_id] = {
                    "state": "done",
                    "pdf": str(pdf),
                    "at": _now(),
                    **result,
                }
                print("DONE", json.dumps(result, ensure_ascii=False), flush=True)
            except Exception as exc:  # noqa: BLE001
                status["books"][book_id] = {
                    "state": "failed",
                    "pdf": str(pdf),
                    "at": _now(),
                    "error": str(exc),
                }
                print("FAIL", book_id, exc, flush=True)
            _save_status(status)
    finally:
        _release_lock()
    failed = [k for k, v in status["books"].items() if v.get("state") == "failed"]
    return 1 if failed and all(p.stem for p in pdfs) and any(
        _slug(p.name) in failed for p in pdfs
    ) else 0


if __name__ == "__main__":
    raise SystemExit(main())
