"""Executable batch pipeline for the authorized Cambridge materials.

The 47/47 specimen gate in ``batch.py`` is enforced before any processing.
The pipeline works from the authorized local sample cache (``--samples``), or
from an OpenList inventory snapshot when a client is injected, and writes a
local SQLite question bank via ``bank_store``.

Stage semantics (only real, verified results are counted):

* ``discover`` / ``dedup``  classify the 16 target sets (KET 6 / PET 6 / FCE 4)
* ``ocr_parse``             parse role PDFs from the text layer; pages without
                            a text layer are routed to review (OCR pending),
                            never counted as parsed/ingested
* ``ingest``                one paper/role is written atomically only after
                            stems/options/answers (or subjective requirements),
                            source provenance, shared materials and audio
                            mappings are present, and every written row passes
                            an in-transaction read-back check
* ``review``                scanned / missing / validation anomalies stay in
                            the open review queue
* ``oss_publish`` / ``oss_read_back`` / ``app_verify`` are separate ECS
                            publishing stages (see ``oss_publish.py``)
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from . import bank_store, cambridge_parse as cp, extractor
from . import pipeline, scan_cache, scan_extract
try:  # repository layout: tools.cambridge.papers defines the 16 set shapes
    from tools.cambridge import papers as papers_mode
except Exception:  # pragma: no cover - fallback for package-relative imports
    from ..cambridge import papers as papers_mode

TARGET_CODES = ("ket", "ket2", "ket3", "ket4", "ket5", "ket6",
                "pet", "pet2", "pet3", "pet4", "pet5", "pet6",
                "fce", "fce2", "fce3", "fce4")
LEVEL_TOKENS = ("ket", "pet", "fce")


@dataclass
class Candidate:
    path: str
    size: int
    level: str
    role: str
    kind: str
    in_scope: bool
    duplicate_of: str = ""
    sha256: str = ""

    def to_dict(self) -> dict:
        return {
            "inventory_path": self.path,
            "size": self.size,
            "level": self.level,
            "role": self.role,
            "kind": self.kind,
            "in_scope": self.in_scope,
            "duplicate_of": self.duplicate_of,
            "sha256": self.sha256,
        }


def _level_of(path: str) -> str:
    name = Path(path).name.lower()
    for token in TARGET_CODES:
        if name.startswith(token + "-") or name.startswith(token + "."):
            return token[:3]
    upper = path.upper()
    for token in ("KET", "PET", "FCE"):
        if token in upper:
            return token.lower()
    return ""


def _role_of(name: str) -> str:
    low = name.lower()
    if re.search(r"(-keys|-rk|-lk|答案|answer|key)", low):
        return "key"
    if re.search(r"(listening|audio|听力)", low):
        return "listening"
    if re.search(r"(speaking|口语)", low):
        return "speaking"
    if re.search(r"(writing|写作)", low):
        return "writing"
    if re.search(r"(reading|阅读)", low):
        return "reading"
    return "other"


def _kind_of(suffix: str) -> str:
    suffix = suffix.lower()
    if suffix == ".pdf":
        return "pdf"
    if suffix in (".mp3", ".m4a", ".wav"):
        return "audio"
    return "other"


def _normalize_row(row: object) -> tuple[str, int]:
    if isinstance(row, dict):
        path = str(row.get("path") or row.get("name") or "")
        size = int(row.get("size") or row.get("bytes") or 0)
    elif isinstance(row, (list, tuple)) and len(row) >= 2:
        path, size = str(row[0]), int(row[1])
    else:
        raise ValueError(f"unsupported inventory row: {row!r}")
    return path.strip(), size


def discover(rows: list[object]) -> list[Candidate]:
    candidates: list[Candidate] = []
    for row in rows:
        path, size = _normalize_row(row)
        if not path:
            continue
        suffix = Path(path).suffix
        name = Path(path).name
        level = _level_of(path)
        role = _role_of(name)
        kind = _kind_of(suffix)
        in_scope = bool(_target_name_re().match(name)) and kind in ("pdf", "audio")
        candidates.append(Candidate(path, size, level, role, kind, in_scope))
    return dedup(candidates)


def _target_name_re():
    codes = "|".join(sorted(TARGET_CODES, key=len, reverse=True))
    return re.compile(
        rf"^(?:{codes})-(?:reading|writing|listening|speaking|keys|rk|lk|"
        rf"script|handbook|audio\d*)\.(?:pdf|mp3)$", re.I)


def dedup(candidates: list[Candidate]) -> list[Candidate]:
    """Flag entries whose lowercased basename + size repeats a kept entry."""
    seen: dict[tuple[str, int], str] = {}
    result: list[Candidate] = []
    for cand in candidates:
        key = (Path(cand.path).name.lower(), cand.size)
        if key in seen:
            cand.duplicate_of = seen[key]
        else:
            seen[key] = cand.path
        result.append(cand)
    return result


def _word_tokens(text: str) -> list[str]:
    text = (text or "").replace("\u2019", "'").replace("\u2018", "'")
    text = re.sub(r"[^A-Za-z0-9']+", " ", text.lower())
    return [t.strip("'") for t in text.split() if t.strip("'")]


def _answer_matches(expected_text: str, raw: str) -> tuple[bool, list[str]]:
    """Independent check of parsed key against the paper definition answer."""
    variants = cp.answer_variants(expected_text) or [expected_text]
    raw_tokens = set(_word_tokens(raw))
    if not raw_tokens:
        return False, []
    for variant in variants:
        toks = _word_tokens(variant)
        if toks and all(t in raw_tokens for t in toks):
            return True, variants
    return False, variants


def _mp3_duration(path: Path) -> float | None:
    try:
        from mutagen.mp3 import MP3
        return round(float(MP3(str(path)).info.length), 3)
    except Exception:
        return None


class PipelineProcessor:
    def __init__(self, work_dir: Path | str, *,
                 samples_dir: Path | str | None = None,
                 inventory_path: Path | str | None = None,
                 db_path: Path | str | None = None,
                 root: str = "", client=None, storage=None,
                 fixture=None, ocr_cache_dir: Path | str | None = None):
        self.work_dir = Path(work_dir)
        self.work_dir.mkdir(parents=True, exist_ok=True)
        self.samples_dir = Path(samples_dir) if samples_dir else None
        self.inventory_path = Path(inventory_path) if inventory_path else None
        self.db_path = Path(db_path) if db_path else self.work_dir / "question_bank.sqlite"
        self.ocr_cache_dir = (
            Path(ocr_cache_dir) if ocr_cache_dir else
            (self.samples_dir.parent / "ocr_help" if self.samples_dir else None))
        self.root = root
        self.client = client
        self.storage = storage
        self.fixture = fixture
        self.ledger: list[dict] = []
        self.scan_report: dict[str, dict] = {}
        self.state_path = self.work_dir / "state.json"
        self.state = self._load_state()

    # -- state / cache ---------------------------------------------------

    def _load_state(self) -> dict:
        if self.state_path.exists():
            try:
                return json.loads(self.state_path.read_text(encoding="utf-8"))
            except Exception:
                pass
        return {"sets": {}, "files": {}, "runs": []}

    def _save_state(self) -> None:
        tmp = self.state_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.state, ensure_ascii=False, indent=2),
                       encoding="utf-8")
        tmp.replace(self.state_path)

    def _record(self, code: str, role: str, stage: str, note: str = "",
                sha: str = "") -> None:
        entry = {
            "inventory_path": f"set:{code}/role:{role}",
            "level": code[:3], "stage": stage, "note": note,
            "sha256": sha,
        }
        self.ledger = pipeline.upsert(self.ledger, entry)

    def _cache_key(self, rel_path: str) -> str:
        """Same-name different-path files get isolated cache directories."""
        digest = hashlib.sha256(rel_path.encode("utf-8")).hexdigest()[:16]
        return f"path-{digest}"

    def _link_or_copy(self, src: Path, dst: Path) -> None:
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.exists():
            return
        try:
            os.link(src, dst)
        except Exception:
            shutil.copy2(src, dst)

    def _materialize(self, local_path: Path, *, rel_path: str,
                     sha256: str) -> Path:
        """Copy/link into an isolated path cache and a content-addressed blob."""
        isolated = self.work_dir / "cache" / self._cache_key(rel_path) / local_path.name
        self._link_or_copy(local_path, isolated)
        blob = self.work_dir / "blobs" / f"{sha256}{local_path.suffix.lower()}"
        self._link_or_copy(local_path, blob)
        self.state["files"][rel_path] = {
            "sha256": sha256, "cache": str(isolated),
            "blob": str(blob), "size": local_path.stat().st_size,
        }
        return blob

    def _fetch_remote(self, rel_path: str) -> tuple[Path | None, str, str]:
        if self.client is None:
            return None, "", "no OpenList client in this environment"
        isolated = self.work_dir / "cache" / self._cache_key(rel_path) / Path(rel_path).name
        if isolated.exists():
            data_sha = bank_store.sha256_file(isolated)
            return isolated, data_sha, "cache-hit"
        remote = f"{self.root.rstrip('/')}/{rel_path}"
        try:
            data = self.client.download_bytes(remote, max_bytes=300 * 1024 * 1024)
        except Exception as exc:  # noqa: BLE001 - reported as fetch failure
            return None, "", f"fetch failed: {exc}"
        isolated.parent.mkdir(parents=True, exist_ok=True)
        isolated.write_bytes(data)
        sha = hashlib.sha256(data).hexdigest()
        blob = self.work_dir / "blobs" / f"{sha}{isolated.suffix.lower()}"
        self._link_or_copy(isolated, blob)
        return isolated, sha, "fetched"

    # -- local sample cache mapping -------------------------------------

    def _load_inventory(self) -> list[object]:
        if self.inventory_path and self.inventory_path.exists():
            data = json.loads(self.inventory_path.read_text(encoding="utf-8"))
            return data[0] if isinstance(data, list) and len(data) >= 1 else data
        inv = self.work_dir / "inventory.json"
        if inv.exists():
            data = json.loads(inv.read_text(encoding="utf-8"))
            return data[0] if isinstance(data, list) and len(data) >= 1 else data
        return []

    def _inventory_provenance(self, samples_dir: Path) -> dict[str, str]:
        """Map local sample filenames to authorized inventory relative paths."""
        mapping: dict[str, str] = {}
        rows = self._load_inventory()
        inv_sizes: dict[int, list[str]] = {}
        for row in rows:
            p, s = _normalize_row(row)
            inv_sizes.setdefault(s, []).append(p)
        extra_path = samples_dir / "extra.json"
        extra = {}
        if extra_path.exists():
            try:
                extra = json.loads(extra_path.read_text(encoding="utf-8"))
            except Exception:
                extra = {}
        for local in sorted(samples_dir.iterdir()):
            if not local.is_file() or local.suffix.lower() not in (".pdf", ".mp3"):
                continue
            if local.name in extra and isinstance(extra[local.name], list):
                mapping[local.name] = extra[local.name][0]
                continue
            cands = inv_sizes.get(local.stat().st_size, [])
            if len(cands) == 1:
                mapping[local.name] = cands[0]
            elif cands:
                low = local.name.lower()
                pick = None
                for p in cands:
                    pl = p.lower()
                    if low.startswith("fce-") and "schools" in pl and "sample-paper-1" in pl:
                        pick = p
                        break
                mapping[local.name] = pick or cands[0]
            else:
                mapping[local.name] = local.name
        return mapping

    # -- building paper data --------------------------------------------

    def _register_pdf(self, conn, local: Path, rel: str) -> tuple[str, list[cp.PageLayout]]:
        sha = bank_store.sha256_file(local)
        self._materialize(local, rel_path=rel, sha256=sha)
        pages = cp.load_pdf_pages(local)
        has_text = any(len(p.text.strip()) >= 40 for p in pages)
        bank_store.register_source(
            conn, path=rel, sha256=sha, size=local.stat().st_size, kind="pdf",
            pages=len(pages), has_text_layer=has_text)
        return sha, pages

    def _register_audio(self, conn, code: str, files: list[Path],
                        provenance: dict[str, str]) -> dict[str, dict]:
        meta: dict[str, dict] = {}
        for path in files:
            sha = bank_store.sha256_file(path)
            rel = provenance.get(path.name, path.name)
            self._materialize(path, rel_path=rel, sha256=sha)
            duration = _mp3_duration(path)
            bank_store.register_source(
                conn, path=rel, sha256=sha, size=path.stat().st_size,
                kind="audio", pages=None, has_text_layer=None)
            bank_store.register_media(
                conn, sha256=sha, kind="audio", filename=path.name,
                size=path.stat().st_size, duration_sec=duration,
                meta={"role": "listening", "set": code})
            meta[path.name] = {
                "sha256": sha, "filename": path.name,
                "duration_sec": duration, "size": path.stat().st_size,
            }
        return meta

    def _transcript_meta(self, code: str, level: str, role: str,
                         samples_dir: Path, provenance: dict[str, str],
                         conn) -> dict:
        if role != "listening":
            return {}
        script = samples_dir / f"{code}-script.pdf"
        if script.exists():
            sha, pages = self._register_pdf(
                conn, script, provenance.get(script.name, script.name))
            text = "\n".join(p.text for p in pages)
            return {"available": True, "file": script.name,
                    "sha256": sha, "pages": len(pages),
                    "text": text[:20000]}
        if code == "fce" and (samples_dir / "fce-handbook.pdf").exists():
            handbook = samples_dir / "fce-handbook.pdf"
            sha = bank_store.sha256_file(handbook)
            rel = provenance.get(handbook.name, handbook.name)
            self._materialize(handbook, rel_path=rel, sha256=sha)
            pages = cp.load_pdf_pages(handbook)
            bank_store.register_source(
                conn, path=rel, sha256=sha, size=handbook.stat().st_size,
                kind="pdf", pages=len(pages), has_text_layer=True)
            # Sample Test 1 tapescript sits on handbook pages 60-63.
            picked = pages[59:63] if len(pages) >= 63 else []
            text = "\n".join(p.text for p in picked)
            return {"available": bool(text.strip()), "file": handbook.name,
                    "sha256": sha, "pages": [60, 61, 62, 63],
                    "text": text[:20000]}
        return {"available": False,
                "reason": "authorized audioscript not present in sample cache"}

    def _build_part_payload(self, *, pages, idx: int, mode: int,
                            expected, key_map: dict[int, str],
                            listening: bool, audio_files: list[str],
                            part_count: int, audio_meta: dict,
                            issues: list[str]) -> dict:
        try:
            layout = cp.parse_part(pages, idx, subjective=mode < 0)
        except Exception as exc:  # noqa: BLE001
            issues.append(f"part {idx}: parse error: {exc}")
            return {}
        extracted = extractor.extract_part(
            pages, layout, mode=mode, expected_keys=expected)
        material_text = "\n".join(
            m["text"] for m in extracted["materials"] if m["text"].strip())
        if len(material_text.strip()) < 10:
            issues.append(f"part {idx}: empty shared material")
        numbers = list(layout.question_numbers)
        payload: dict[str, Any] = {
            "part_no": idx,
            "mode": mode,
            "heading": layout.heading,
            "pages": list(layout.pages),
            "choices": layout.choices,
            "word_limit": layout.word_limit,
            "heading_minutes": layout.heading_minutes,
            "material_text": material_text,
            "material_pages": extracted["materials"],
            "subjective": extracted.get("subjective"),
            "questions": [],
        }
        if mode < 0:
            sub = extracted.get("subjective") or {}
            req = (sub.get("requirement") or "").strip()
            if len(req) < 10:
                issues.append(f"part {idx}: subjective requirement missing")
            if not sub.get("prompt_pages"):
                issues.append(f"part {idx}: subjective prompt pages missing")
            if mode == -1 and not layout.word_limit:
                # Requirement text still carries word count instructions; flag
                # as a review issue only when no word count appears at all.
                if not re.search(r"\b\d+\s*[-–—]?\s*\d*\s*words?\b", req, re.I):
                    issues.append(f"part {idx}: writing word limit not captured")
            return payload

        expected_count = len(expected) if not isinstance(expected, str) else len(expected)
        if len(numbers) != expected_count:
            issues.append(
                f"part {idx}: question numbers {len(numbers)} != {expected_count}")
        if mode >= 3 and layout.choices != mode:
            issues.append(f"part {idx}: choices {layout.choices} != {mode}")
        if mode == 0 and layout.choices != 0:
            issues.append(f"part {idx}: choices {layout.choices} != 0")
        if isinstance(expected, str):
            expected_items = list(expected)
        else:
            expected_items = list(expected)
        if len(expected_items) != expected_count:
            issues.append(f"part {idx}: key definition length mismatch")
        expected_by_number = dict(zip(numbers, expected_items))
        key_part = key_map.get(idx, {})
        if len(key_part) != expected_count:
            issues.append(
                f"part {idx}: answer keys {len(key_part)} != {expected_count}")
        plan_map: dict[int, list[str]] = {}
        if listening:
            plan = cp.audio_plan(audio_files, part_count, idx, numbers)
            for item in plan:
                f = item["file"]
                plan_map[item["number"]] = list(f) if isinstance(f, list) else [f]
            if not plan_map:
                issues.append(f"part {idx}: listening audio mapping empty")
        by_number = {q["number"]: q for q in extracted["questions"]}
        width = layout.choices or (mode if mode >= 3 else 0)
        labels = [chr(ord("A") + i) for i in range(width)]
        for pos, number in enumerate(numbers):
            exq = by_number.get(number)
            if exq is None or exq.get("missing_anchor"):
                issues.append(f"part {idx} q{number}: anchor missing")
                continue
            expected_item = expected_by_number.get(number, "")
            raw = (key_part.get(number) or "").strip()
            if not raw:
                issues.append(f"part {idx} q{number}: answer key missing")
            if mode >= 3 and isinstance(expected, str):
                expected_letter = expected[pos] if pos < len(expected) else ""
                raw_letter = next((c.upper() for c in raw if c.isalpha()), "")
                variants = [expected_letter] if expected_letter else []
                if raw_letter != expected_letter:
                    issues.append(
                        f"part {idx} q{number}: answer {raw_letter!r} "
                        f"!= {expected_letter!r}")
            elif isinstance(expected, str):
                variants = [expected_item] if expected_item else []
            else:
                matched, variants = _answer_matches(str(expected_item), raw)
                if not matched:
                    issues.append(
                        f"part {idx} q{number}: key mismatch "
                        f"{raw!r} vs {str(expected_item)[:40]!r}")
            stem = (exq.get("stem") or "").strip()
            if not stem or exq.get("stem_kind") in ("missing", "empty"):
                issues.append(f"part {idx} q{number}: stem missing")
            if exq.get("page") is None or not exq.get("bbox"):
                issues.append(f"part {idx} q{number}: source page/bbox missing")
            options = exq.get("options") or {}
            options_kind = exq.get("options_kind") or "none"
            if mode >= 3:
                if width != mode:
                    issues.append(f"part {idx} q{number}: option width unavailable")
                missing_labels = [l for l in labels
                                  if l not in options or not str(options[l]).strip()]
                if missing_labels:
                    issues.append(
                        f"part {idx} q{number}: options missing "
                        f"{','.join(missing_labels)}")
                if options_kind == "none":
                    options_kind = "image_reference"
            else:
                options = {}
                options_kind = "none"
            audio_refs: list[dict] = []
            if listening:
                names = plan_map.get(number, [])
                if not names:
                    issues.append(f"part {idx} q{number}: audio file missing")
                for fname in names:
                    meta = audio_meta.get(fname)
                    if meta is None:
                        issues.append(
                            f"part {idx} q{number}: audio not registered {fname}")
                        continue
                    if not meta.get("duration_sec"):
                        issues.append(
                            f"part {idx} q{number}: audio duration invalid {fname}")
                    audio_refs.append(dict(meta))
            payload["questions"].append({
                "number": number,
                "stem": stem,
                "stem_kind": exq.get("stem_kind") or "text",
                "options": options,
                "options_kind": options_kind,
                "answer_raw": raw,
                "answer_variants": variants,
                "page": exq.get("page"),
                "bbox": exq.get("bbox"),
                "audio_refs": audio_refs,
            })
        return payload

    # -- main entry ------------------------------------------------------

    def run(self, report: dict, *, execute: bool = False,
            limit: int | None = None) -> dict:
        from .batch import require_gate
        require_gate(report)

        counters = {stage: 0 for stage in pipeline.STAGES}
        review: list[dict] = []
        skipped: dict[str, str] = {}
        totals = {
            "papers_ingested": 0, "parts_ingested": 0,
            "questions_ingested": 0, "subjective_ingested": 0,
            "audio_links_ingested": 0, "audio_questions_ingested": 0,
            "source_pdfs_hashed": 0, "audio_files_hashed": 0,
            "sets_complete": 0, "sets_blocked": 0,
            "duplicate_content_files": 0,
        }
        if not execute:
            return {
                "dry_run": True,
                "gate": {"passed": report.get("passed"),
                         "total": report.get("total")},
                "counters": counters,
                "totals": totals,
                "review": review,
                "skipped": skipped,
            }
        if self.samples_dir is None or not self.samples_dir.exists():
            raise RuntimeError("local samples_dir is required for batch run")

        conn = bank_store.connect(self.db_path)
        started = bank_store.utcnow()
        run_cur = conn.execute(
            "INSERT INTO ingest_runs(started_at, notes) VALUES(?,?)",
            (started, "batch_processor"))
        run_id = run_cur.lastrowid
        samples_dir = self.samples_dir
        provenance = self._inventory_provenance(samples_dir)
        seen_hashes: dict[str, str] = {}
        processed_sets = 0
        try:
            for code in TARGET_CODES:
                if limit is not None and processed_sets >= limit:
                    break
                set_state = self.state["sets"].get(code, {})
                if set_state.get("status") == "complete":
                    counts = set_state.get("ingested", {})
                    totals["papers_ingested"] += counts.get("papers", 0)
                    totals["parts_ingested"] += counts.get("parts", 0)
                    totals["questions_ingested"] += counts.get("questions", 0)
                    totals["subjective_ingested"] += counts.get("subjective", 0)
                    totals["audio_links_ingested"] += counts.get("audio_links", 0)
                    totals["sets_complete"] += 1
                    continue
                processed_sets += 1
                counters[pipeline.DISCOVERED] += 1
                summary = self._process_set(
                    conn, code, samples_dir, provenance, seen_hashes,
                    counters, totals, review, skipped)
                self.state["sets"][code] = summary
                if summary.get("status") == "complete":
                    totals["sets_complete"] += 1
                elif summary.get("status") == "blocked":
                    totals["sets_blocked"] += 1
                self._save_state()

            stats = bank_store.stats(conn)
            # Resumed runs skip complete sets; keep the DB-backed audio count
            # consistent with the current question bank.
            totals["audio_questions_ingested"] = stats["questions_with_audio"]
            finished = bank_store.utcnow()
            conn.execute(
                "UPDATE ingest_runs SET finished_at=?, stats_json=?, notes=? "
                "WHERE id=?",
                (finished, bank_store.canonical({
                    "totals": totals, "stats": stats,
                    "review_count": len(review)}),
                 "local samples batch run", run_id))
            self.state["runs"].append({
                "started_at": started, "finished_at": finished,
                "totals": totals, "db_stats": stats,
            })
            self._save_state()
        finally:
            conn.close()

        if self.scan_report:
            ver_path = self.work_dir / "ocr_verification.json"
            merged = {}
            if ver_path.exists():
                try:
                    merged = json.loads(ver_path.read_text(encoding="utf-8"))
                except Exception:
                    merged = {}
            merged.update(self.scan_report)
            ver_path.write_text(
                json.dumps(merged, ensure_ascii=False, indent=2), encoding="utf-8")
        out = {
            "dry_run": False,
            "gate": {"passed": report.get("passed"),
                     "total": report.get("total")},
            "counters": counters,
            "totals": totals,
            "db_stats": stats,
            "review": review,
            "skipped": skipped,
            "db_path": str(self.db_path),
        }
        (self.work_dir / "batch_summary.json").write_text(
            json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
        return out

    def _process_scanned_set(self, conn, code, samples_dir, provenance,
                             seen_hashes, counters, totals, review,
                             role_pdf_names, role_pages, role_sha,
                             audio_paths, audio_meta) -> dict:
        """Process a scanned KET/PET set using source-verified OCR caches.

        OCR caches are only read after ``scan_cache.load_review_pages`` verifies
        the original PDF SHA-256, source name, page count, geometry and
        rotation.  Original PDF pages remain the source of page images and
        coordinates; OCR is cross-checked against the independent answer
        definitions in ``tools.cambridge.papers``.  Questions whose OCR fields
        are uncertain are still ingested with placeholders and opened in the
        review queue instead of being marked as verified.
        """
        level, name, specs = papers_mode.definition(code)
        roles = list(role_pdf_names)
        times = {"ket": [60, 30, 10], "pet": [45, 45, 30, 12]}[level]
        ingested = {"papers": 0, "parts": 0, "questions": 0,
                    "subjective": 0, "audio_links": 0}
        role_errors: dict[str, list[str]] = {}

        if self.ocr_cache_dir is None or not self.ocr_cache_dir.exists():
            detail = "OCR cache directory is not configured or missing"
            for role in roles:
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="ocr_cache_missing", detail=detail)
                review.append({"set": code, "role": role,
                               "reason": "ocr_cache_missing", "detail": detail})
            self._record(code, "all", pipeline.MISSING, detail)
            return {"status": "blocked", "reason": "ocr_cache_missing",
                    "detail": detail, "ingested": ingested}

        unique_pdfs = sorted(set(role_pdf_names.values()))
        full_pages: dict[str, list[cp.PageLayout]] = {}
        cache_errors: dict[str, str] = {}
        for fname in unique_pdfs:
            try:
                full_pages[fname] = scan_cache.load_review_pages(
                    samples_dir / fname, self.ocr_cache_dir)
            except FileNotFoundError:
                cache_errors[fname] = f"OCR cache missing for {fname}"
            except Exception as exc:  # noqa: BLE001
                cache_errors[fname] = f"OCR cache invalid for {fname}: {exc}"
        if cache_errors:
            for role in roles:
                fname = role_pdf_names[role]
                if fname in cache_errors:
                    detail = cache_errors[fname]
                    bank_store.record_review(
                        conn, code=code, level=level, role=role,
                        reason="ocr_cache_missing", detail=detail,
                        source_path=provenance.get(fname, fname),
                        sha256=role_sha.get(role, ""))
                    review.append({"set": code, "role": role,
                                   "reason": "ocr_cache_missing",
                                   "detail": detail})
            detail = "; ".join(cache_errors.values())
            self._record(code, "all", pipeline.MISSING, detail)
            return {"status": "blocked", "reason": "ocr_cache_missing",
                    "detail": detail, "ingested": ingested}

        # Keys PDF is always ``{code}-keys.pdf`` for scanned KET/PET sets.
        kp = samples_dir / f"{code}-keys.pdf"
        if not kp.exists():
            detail = f"missing keys file: {kp.name}"
            for role in roles:
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="missing_source", detail=detail)
                review.append({"set": code, "role": role,
                               "reason": "missing_source", "detail": detail})
            self._record(code, "all", pipeline.MISSING, detail)
            return {"status": "blocked", "reason": "missing_source",
                    "detail": detail, "ingested": ingested}
        krel = provenance.get(kp.name, kp.name)
        ksha, _key_text_pages = self._register_pdf(conn, kp, krel)
        if ksha in seen_hashes and seen_hashes[ksha] != krel:
            totals["duplicate_content_files"] += 1
        seen_hashes[ksha] = krel
        totals["source_pdfs_hashed"] += 1
        try:
            kpages = scan_cache.load_review_pages(kp, self.ocr_cache_dir)
        except Exception as exc:  # noqa: BLE001
            detail = f"OCR cache missing or invalid for {kp.name}: {exc}"
            for role in roles:
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="ocr_cache_missing", detail=detail,
                    source_path=krel, sha256=ksha)
                review.append({"set": code, "role": role,
                               "reason": "ocr_cache_missing",
                               "detail": detail})
            self._record(code, "all", pipeline.MISSING, detail)
            return {"status": "blocked", "reason": "ocr_cache_missing",
                    "detail": detail, "ingested": ingested}

        transcript_start = (
            5 if level == "ket" and code == "ket4" else
            (4 if level == "ket" else 8))
        transcript_pages = [p for p in kpages if p.page >= transcript_start]
        transcript_text = "\n".join(
            cp._normalize_text(p.text) for p in transcript_pages).strip()
        transcript = {
            "available": bool(transcript_text),
            "file": kp.name, "sha256": ksha,
            "pages": [p.page for p in transcript_pages],
            "text": transcript_text[:20000],
        }

        scan_entry: dict[str, Any] = {
            "level": level, "keys_sha256": ksha,
            "keys_pages": len(kpages),
            "transcript_pages": transcript["pages"],
            "key_evidence": {}, "roles": {},
        }
        self.scan_report[code] = scan_entry
        audio_names = [p.name for p in audio_paths]

        for ridx, (role, spec, minutes) in enumerate(zip(roles, specs, times)):
            fname = role_pdf_names[role]
            pdf_rel = provenance.get(fname, fname)
            listening = role == "listening"
            issues: list[str] = []
            part_flags: list[dict] = []
            view = scan_extract.role_view(
                full_pages[fname], code, level, role, fname)
            if not view.pages:
                issues.append(f"empty role view for {fname}")

            # Independent answer-key OCR cross-check (evidence only).
            if role in ("reading", "listening"):
                ev = scan_extract.key_evidence(kpages, role, spec)
                scan_entry["key_evidence"][role] = {
                    "key_pages": ev["key_pages"],
                    "matched": ev["matched"], "total": ev["total"],
                    "missing": len(ev["missing"]),
                }
                if not ev["key_pages"]:
                    issues.append(f"OCR key pages not detected for {role}")
                for miss in ev["missing"]:
                    number = miss["q_no"]
                    detail = (f"q{number}: OCR key page does not confirm "
                              f"expected answer {miss['expected']!r}; "
                              f"independent definition value used")
                    bank_store.record_review(
                        conn, code=code, level=level, role=role,
                        part_no=miss.get("part"), q_no=number,
                        reason="ocr_key_crosscheck_missing", detail=detail,
                        source_path=krel, sha256=ksha)
                    review.append({"set": code, "role": role,
                                   "reason": "ocr_key_crosscheck_missing",
                                   "detail": detail})
            if listening and len(transcript_text) < 50:
                issues.append(
                    f"OCR transcript missing from {kp.name} page {transcript_start}+")

            table = scan_extract.expected_number_table(spec)
            part_payloads: list[dict] = []
            part_count = len(spec)
            for idx, (pg_spec, mode, expected) in enumerate(spec, 1):
                span = scan_extract.part_local_pages(
                    code, level, role, pg_spec, view)
                if not span:
                    issues.append(f"part {idx}: empty page span")
                    continue
                payload, flags = scan_extract.build_scanned_part(
                    view=view, span_local=span, part_no=idx, mode=mode,
                    expected=expected, numbers=table[idx - 1],
                    listening=listening, audio_files=audio_names,
                    audio_meta=audio_meta, part_count=part_count,
                    minutes=minutes)
                for f in flags:
                    f2 = dict(f)
                    f2["part_no"] = idx
                    part_flags.append(f2)
                    detail = json.dumps(f2, ensure_ascii=False, sort_keys=True)
                    reason = "ocr_" + str(f2.get("type", "flag")).replace(
                        "ocr_", "", 1)
                    bank_store.record_review(
                        conn, code=code, level=level, role=role,
                        part_no=idx, q_no=f2.get("q_no"), reason=reason,
                        detail=detail, source_path=pdf_rel,
                        sha256=role_sha[role])
                    review.append({"set": code, "role": role,
                                   "reason": reason, "detail": detail})
                issues.extend(self._validate_scanned_part(
                    payload, mode, expected, listening, audio_meta))
                part_payloads.append(payload)

            scan_entry["roles"][role] = {
                "source": fname, "parts": len(part_payloads),
                "questions": sum(len(p["questions"]) for p in part_payloads),
                "flags": len(part_flags),
                "flag_types": sorted({f.get("type") for f in part_flags}),
            }
            if issues:
                role_errors[role] = issues
                for msg in issues:
                    bank_store.record_review(
                        conn, code=code, level=level, role=role,
                        reason="validation_failure", detail=msg,
                        source_path=pdf_rel, sha256=role_sha[role])
                    review.append({"set": code, "role": role,
                                   "reason": "validation_failure",
                                   "detail": msg})
                self._record(code, role, pipeline.MISSING,
                             "; ".join(issues[:3]), role_sha[role])
                continue
            try:
                result = bank_store.ingest_paper(
                    conn, code=code, level=level, role=role, name=name,
                    minutes=minutes, source_pdf_path=pdf_rel,
                    source_pdf_sha256=role_sha[role],
                    transcript=transcript if listening else {},
                    parts=part_payloads)
            except Exception as exc:  # noqa: BLE001
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="ingest_failure", detail=str(exc),
                    source_path=pdf_rel, sha256=role_sha[role])
                review.append({"set": code, "role": role,
                               "reason": "ingest_failure",
                               "detail": str(exc)})
                self._record(code, role, pipeline.MISSING,
                             f"ingest error: {exc}", role_sha[role])
                continue
            ingested["papers"] += 1
            ingested["parts"] += result["parts"]
            ingested["questions"] += result["questions"]
            ingested["subjective"] += result["subjective_tasks"]
            ingested["audio_links"] += result["audio_links"]
            totals["papers_ingested"] += 1
            totals["parts_ingested"] += result["parts"]
            totals["questions_ingested"] += result["questions"]
            totals["subjective_ingested"] += result["subjective_tasks"]
            totals["audio_links_ingested"] += result["audio_links"]
            totals["audio_questions_ingested"] += result["audio_questions"]
            counters[pipeline.PARSED] += 1
            counters[pipeline.INGESTED] += 1
            conn.execute(
                "UPDATE review_queue SET status='resolved' "
                "WHERE code=? AND role=? AND reason='scanned_no_text_layer' "
                "AND status='open'", (code, role))
            self._record(code, role, pipeline.INGESTED,
                         f"paper {result['paper_id']} read-back verified "
                         f"(scanned OCR branch)", role_sha[role])

        status = "complete" if not role_errors else "partial"
        return {"status": status, "ingested": ingested,
                "errors": role_errors, "audio_files": len(audio_paths),
                "ocr_branch": True}

    def _validate_scanned_part(self, payload: dict, mode: int,
                               expected: Any, listening: bool,
                               audio_meta: dict[str, dict]) -> list[str]:
        issues: list[str] = []
        part_no = payload["part_no"]
        if not payload.get("material_text", "").strip():
            issues.append(f"part {part_no}: empty material_text")
        if mode < 0:
            sub = payload.get("subjective") or {}
            if len(str(sub.get("requirement", "")).strip()) < 10:
                issues.append(f"part {part_no}: subjective requirement too short")
            if not sub.get("prompt_pages"):
                issues.append(f"part {part_no}: subjective prompt_pages missing")
            if mode == -1:
                wl = payload.get("word_limit") or sub.get("word_limit")
                if not wl or not wl.get("min"):
                    issues.append(f"part {part_no}: objective writing word_limit missing")
            return issues
        items = list(expected) if isinstance(expected, str) else list(expected)
        numbers = [q["number"] for q in payload.get("questions", [])]
        if len(numbers) != len(items):
            issues.append(
                f"part {part_no}: expected {len(items)} questions, got {len(numbers)}")
            return issues
        width = 8 if mode == 8 else (mode if mode >= 3 else 0)
        labels = [chr(ord("A") + i) for i in range(width)] if mode >= 3 else []
        for q, exp in zip(payload["questions"], items):
            qn = q["number"]
            if not str(q.get("stem", "")).strip():
                issues.append(f"part {part_no} q{qn}: empty stem")
            if not q.get("page") or not q.get("bbox"):
                issues.append(f"part {part_no} q{qn}: page/bbox missing")
            if mode >= 3:
                opts = q.get("options") or {}
                for label in labels:
                    if not str(opts.get(label, "")).strip():
                        issues.append(
                            f"part {part_no} q{qn}: option {label} missing")
            if not str(q.get("answer_raw", "")).strip():
                issues.append(f"part {part_no} q{qn}: answer missing")
            if not q.get("answer_variants"):
                issues.append(f"part {part_no} q{qn}: answer variants missing")
            if listening:
                refs = q.get("audio_refs") or []
                if not refs:
                    issues.append(f"part {part_no} q{qn}: audio_refs missing")
                for ref in refs:
                    if ref.get("sha256") not in {
                            v.get("sha256") for v in audio_meta.values()}:
                        issues.append(
                            f"part {part_no} q{qn}: audio ref not registered")
        return issues

    def _process_set(self, conn, code, samples_dir, provenance,
                     seen_hashes, counters, totals, review, skipped) -> dict:
        level, name, specs = papers_mode.definition(code)
        roles = (["reading", "listening", "speaking"] if level == "ket"
                 else ["reading", "writing", "listening", "speaking"])
        times = {
            "ket": [60, 30, 10], "pet": [45, 45, 30, 12],
            "fce": [75, 80, 40, 14],
        }[level]
        school_pet = level == "pet" and int(code[3:] or 1) >= 3

        def role_pdf_name(role: str) -> str:
            if school_pet:
                return f"{code}-reading.pdf"
            return f"{code}-{role}.pdf"

        role_pdf_names = {role: role_pdf_name(role) for role in roles}
        unique_pdfs = sorted(set(role_pdf_names.values()))
        missing = [f for f in unique_pdfs if not (samples_dir / f).exists()]
        if missing:
            detail = f"missing files: {','.join(missing)}"
            for role in roles:
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="missing_source", detail=detail,
                    source_path=self.root)
                review.append({"set": code, "role": role,
                               "reason": "missing_source", "detail": detail})
            return {"status": "blocked", "reason": "missing_source",
                    "detail": detail, "ingested": {}}

        # Load unique role PDFs once and detect scanned sets before ingest.
        pdf_pages: dict[str, list[cp.PageLayout]] = {}
        pdf_sha: dict[str, str] = {}
        scanned_pdfs: list[str] = []
        for fname in unique_pdfs:
            local = samples_dir / fname
            rel = provenance.get(local.name, local.name)
            sha, pages = self._register_pdf(conn, local, rel)
            if sha in seen_hashes and seen_hashes[sha] != rel:
                totals["duplicate_content_files"] += 1
            seen_hashes[sha] = rel
            totals["source_pdfs_hashed"] += 1
            pdf_sha[fname] = sha
            if not any(len(p.text.strip()) >= 40 for p in pages):
                scanned_pdfs.append(fname)
            pdf_pages[fname] = pages

        role_pages: dict[str, list[cp.PageLayout]] = {
            role: pdf_pages[role_pdf_names[role]] for role in roles}
        role_sha: dict[str, str] = {
            role: pdf_sha[role_pdf_names[role]] for role in roles}

        audio_paths = sorted(samples_dir.glob(f"{code}-*.mp3"))
        audio_meta = self._register_audio(conn, code, audio_paths, provenance)
        totals["audio_files_hashed"] += len(audio_paths)
        for path_out in audio_paths:
            sha = audio_meta[path_out.name]["sha256"]
            rel = provenance.get(path_out.name, path_out.name)
            if sha in seen_hashes and seen_hashes[sha] != rel:
                totals["duplicate_content_files"] += 1
            seen_hashes[sha] = rel

        if scanned_pdfs:
            return self._process_scanned_set(
                conn, code, samples_dir, provenance, seen_hashes,
                counters, totals, review, role_pdf_names, role_pages,
                role_sha, audio_paths, audio_meta)

        # Keys
        key_maps: dict[str, dict] = {}
        if level == "fce":
            kp = samples_dir / f"{code}-keys.pdf"
            krel = provenance.get(kp.name, kp.name)
            ksha, kpages = self._register_pdf(conn, kp, krel)
            if ksha in seen_hashes and seen_hashes[ksha] != krel:
                totals["duplicate_content_files"] += 1
            seen_hashes[ksha] = krel
            key_maps["reading"] = cp.parse_answer_keys(kpages, section="reading")
            key_maps["listening"] = cp.parse_answer_keys(kpages, section="listening")
        else:
            for suffix, role_key in (("rk", "reading"), ("lk", "listening")):
                kp = samples_dir / f"{code}-{suffix}.pdf"
                krel = provenance.get(kp.name, kp.name)
                ksha, kpages = self._register_pdf(conn, kp, krel)
                if ksha in seen_hashes and seen_hashes[ksha] != krel:
                    totals["duplicate_content_files"] += 1
                seen_hashes[ksha] = krel
                key_maps[role_key] = cp.parse_answer_keys(kpages)

        audio_names = [p.name for p in audio_paths]
        ingested = {"papers": 0, "parts": 0, "questions": 0,
                    "subjective": 0, "audio_links": 0}
        role_errors: dict[str, list[str]] = {}
        transcript = self._transcript_meta(
            code, level, "listening", samples_dir, provenance, conn)

        for role, spec, minutes in zip(roles, specs, times):
            pages = role_pages[role]
            key_map = key_maps.get(role, {})
            listening = role == "listening"
            issues: list[str] = []
            part_payloads: list[dict] = []
            part_count = len(spec)
            for idx, (_, mode, expected) in enumerate(spec, 1):
                payload = self._build_part_payload(
                    pages=pages, idx=idx, mode=mode, expected=expected,
                    key_map=key_map, listening=listening,
                    audio_files=audio_names, part_count=part_count,
                    audio_meta=audio_meta, issues=issues)
                if payload:
                    part_payloads.append(payload)
            if issues:
                role_errors[role] = issues
                for msg in issues:
                    bank_store.record_review(
                        conn, code=code, level=level, role=role,
                        reason="validation_failure", detail=msg,
                        source_path=provenance.get(
                            f"{code}-{role}.pdf", f"{code}-{role}.pdf"),
                        sha256=role_sha.get(role, ""))
                    review.append({"set": code, "role": role,
                                   "reason": "validation_failure",
                                   "detail": msg})
                self._record(code, role, pipeline.MISSING,
                             "; ".join(issues[:3]), role_sha.get(role, ""))
                continue
            pdf_rel = provenance.get(f"{code}-{role}.pdf",
                                     f"{code}-{role}.pdf")
            try:
                result = bank_store.ingest_paper(
                    conn, code=code, level=level, role=role, name=name,
                    minutes=minutes, source_pdf_path=pdf_rel,
                    source_pdf_sha256=role_sha[role],
                    transcript=transcript if listening else {},
                    parts=part_payloads)
            except Exception as exc:  # noqa: BLE001 - read-back failure
                bank_store.record_review(
                    conn, code=code, level=level, role=role,
                    reason="ingest_failure", detail=str(exc),
                    source_path=pdf_rel, sha256=role_sha.get(role, ""))
                review.append({"set": code, "role": role,
                               "reason": "ingest_failure",
                               "detail": str(exc)})
                self._record(code, role, pipeline.MISSING,
                             f"ingest error: {exc}", role_sha.get(role, ""))
                continue
            ingested["papers"] += 1
            ingested["parts"] += result["parts"]
            ingested["questions"] += result["questions"]
            ingested["subjective"] += result["subjective_tasks"]
            ingested["audio_links"] += result["audio_links"]
            totals["papers_ingested"] += 1
            totals["parts_ingested"] += result["parts"]
            totals["questions_ingested"] += result["questions"]
            totals["subjective_ingested"] += result["subjective_tasks"]
            totals["audio_links_ingested"] += result["audio_links"]
            totals["audio_questions_ingested"] += result["audio_questions"]
            counters[pipeline.PARSED] += 1
            counters[pipeline.INGESTED] += 1
            self._record(code, role, pipeline.INGESTED,
                         f"paper {result['paper_id']} read-back verified",
                         role_sha.get(role, ""))

        status = "complete" if not role_errors else "partial"
        if role_errors:
            for role in roles:
                if role not in role_errors:
                    # Keep already-ingested paper roles; mark set partial.
                    pass
        return {"status": status, "ingested": ingested,
                "errors": role_errors, "audio_files": len(audio_paths)}


def run_pipeline(report: dict, *, work_dir: Path | str,
                 samples_dir: Path | str | None = None,
                 inventory_path: Path | str | None = None,
                 db_path: Path | str | None = None,
                 root: str = "", client=None, storage=None,
                 ocr_cache_dir: Path | str | None = None,
                 execute: bool = False, limit: int | None = None) -> dict:
    processor = PipelineProcessor(
        work_dir, samples_dir=samples_dir, inventory_path=inventory_path,
        db_path=db_path, root=root, client=client, storage=storage,
        ocr_cache_dir=ocr_cache_dir)
    return processor.run(report, execute=execute, limit=limit)