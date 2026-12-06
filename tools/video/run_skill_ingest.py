#!/usr/bin/env python3
"""Skill-driven video analysis for catalog rows (analyze → confirm → then补字幕).

Hard order (V1.3 + user sequencing):
  1) Softsub / transcript → classify (skill_tag / topic_tags / CEFR / confidence)
  2) Emit keep / review / drop 清单 for human confirmation
  3) Only after explicit go-ahead: attach-subs / OSS / translate

Does NOT upload OSS or run DeepSeek translate by default.

Skills / tools used:
  - video-transcribe (`fetch_transcript.py`) when local/shared softsub missing
  - daily_video_ingest.classify() for fact-layer tags
  - optional video-keyframes only if needs_visual=true (not run here)

Usage:
  python3 tools/video/run_skill_ingest.py --self-check
  python3 tools/video/run_skill_ingest.py --dry-run --limit 20
  python3 tools/video/run_skill_ingest.py --limit 60 --prefer-short
  python3 tools/video/run_skill_ingest.py --write-catalog   # apply analysis fields
  python3 tools/video/ingest_video.py skill-analyze --limit 60

Outputs:
  tools/video/out/skill_ingest_report_{date}.json
  tools/video/out/skill_confirm_list_{date}.md
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from collections import Counter
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools" / "video"))

from daily_video_ingest import (  # noqa: E402
    MIN_CONFIDENCE,
    Classification,
    TranscriptStats,
    _append_review,
    _segments_stats,
    classify,
)

CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
TAXONOMY = REPO / "services" / "api" / "data" / "video_taxonomy.json"
OUT_DIR = REPO / "tools" / "video" / "out"
WORK = REPO / "tools" / "video" / ".work" / "skill_ingest"
SUBS_CACHE = REPO / "tools" / "video" / ".work" / "ingest" / "subs"
ASR_CACHE = REPO / "tools" / "video" / ".work" / "ingest" / "asr"
TRANSCRIBE = (
    REPO / ".agents" / "skills" / "video-transcribe" / "scripts" / "fetch_transcript.py"
)
REVIEW_QUEUE = REPO / "tools" / "video" / "data" / "review_queue.json"

HAN_RE = re.compile(r"[\u4e00-\u9fff]")
LATIN_RE = re.compile(r"[A-Za-z]")
TS_RE = re.compile(
    r"(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})"
)


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _load_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def _save_json(path: Path, data: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _is_loose(row: dict[str, Any]) -> bool:
    return not row.get("series_id") and not row.get("package_id")


def _needs_analysis(row: dict[str, Any]) -> bool:
    cls = row.get("classification") if isinstance(row.get("classification"), dict) else {}
    if cls.get("confidence") is not None:
        return False
    if row.get("confidence") is not None and isinstance(row.get("classification"), dict):
        return False
    return True


def _watch_url(row: dict[str, Any]) -> str:
    url = str(row.get("watch_url") or "").strip()
    if url:
        return url
    src = str(row.get("source_type") or "").lower()
    eid = str(row.get("external_id") or "").strip()
    if src == "bilibili" and eid.startswith("BV"):
        return f"https://www.bilibili.com/video/{eid}"
    if src == "youtube" and eid:
        return f"https://www.youtube.com/watch?v={eid}"
    return ""


def _ts_to_sec(h: str | None, m: str, s: str, ms: str) -> float:
    hours = int(h or 0)
    milli = int((ms + "000")[:3])
    return hours * 3600 + int(m) * 60 + int(s) + milli / 1000.0


def parse_srt_segments(text: str) -> list[dict[str, Any]]:
    """SRT/VTT → segments list compatible with daily_video_ingest._segments_stats."""
    body = re.sub(r"^WEBVTT.*?\n\n", "", text.lstrip(), count=1, flags=re.I | re.S)
    segs: list[dict[str, Any]] = []
    for block in re.split(r"\n\s*\n", body.strip()):
        lines = [ln.strip() for ln in block.splitlines() if ln.strip()]
        if not lines:
            continue
        if lines[0].isdigit() and len(lines) >= 2:
            lines = lines[1:]
        if not lines or "-->" not in lines[0]:
            continue
        m = TS_RE.search(lines[0].replace(" ", ""))
        if not m:
            # looser: split on -->
            left, _, right = lines[0].partition("-->")
            left, right = left.strip(), right.strip().split()[0] if right.strip() else ""
            m2 = re.match(
                r"(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})", left.replace(" ", "")
            )
            m3 = re.match(
                r"(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})", right.replace(" ", "")
            )
            if not m2 or not m3:
                continue
            start = _ts_to_sec(*m2.groups())
            end = _ts_to_sec(*m3.groups())
        else:
            g = m.groups()
            start = _ts_to_sec(g[0], g[1], g[2], g[3])
            end = _ts_to_sec(g[4], g[5], g[6], g[7])
        sentence = " ".join(lines[1:]).strip()
        sentence = re.sub(r"<[^>]+>", "", sentence)
        sentence = re.sub(r"\s+", " ", sentence).strip()
        if not sentence:
            continue
        if end <= start:
            end = start + 2.0
        segs.append({"start": start, "end": end, "text": sentence})
    return segs


def spoken_english_check(text: str) -> tuple[bool, float, str]:
    """Heuristic: enough Latin letters vs Han / total letters → English spoken content."""
    if not text or not text.strip():
        return False, 0.0, "empty transcript"
    latin = len(LATIN_RE.findall(text))
    han = len(HAN_RE.findall(text))
    letters = latin + han
    if letters < 40:
        return False, 0.0, f"too little letter signal ({letters})"
    ratio = latin / letters
    if han > latin * 0.35 and ratio < 0.75:
        return False, round(ratio, 3), f"han-heavy (latin_ratio={ratio:.2f})"
    if ratio < 0.55:
        return False, round(ratio, 3), f"latin_ratio={ratio:.2f} below English floor"
    return True, round(ratio, 3), f"latin_ratio={ratio:.2f}"


def find_local_en_srt(row: dict[str, Any]) -> Path | None:
    """Softsub-first: local caches only (no OSS upload side effects)."""
    eid = str(row.get("external_id") or "").strip()
    rid = str(row.get("id") or "").strip()
    candidates: list[Path] = []
    if eid:
        candidates.extend(
            [
                SUBS_CACHE / "bilibili" / eid / "en.srt",
                SUBS_CACHE / "bilibili" / "gaming_new" / eid / "en.srt",
                SUBS_CACHE / "bilibili" / "aaa_new" / eid / "en.srt",
                SUBS_CACHE / "bilibili" / "re4" / eid / "en.srt",
                ASR_CACHE / eid / "en.srt",
                WORK / "shared_en" / eid / "en.srt",
                WORK / "oss_en" / eid / "en.srt",
                WORK / rid / "en.srt",
            ]
        )
        # any en.srt under subs tree matching BV folder name
        if SUBS_CACHE.exists():
            for p in SUBS_CACHE.rglob("en.srt"):
                if eid in p.parts:
                    candidates.append(p)
    # also accept already-downloaded skill work transcript sibling
    for p in candidates:
        if p.is_file() and p.stat().st_size > 40:
            return p
    return None


def srt_to_payload(path: Path, *, source: str) -> dict[str, Any]:
    text = path.read_text(encoding="utf-8", errors="replace")
    segs = parse_srt_segments(text)
    quality = "ok" if len(segs) >= 8 else ("low" if segs else "unknown")
    return {
        "segments": segs,
        "quality": {"status": quality},
        "source": source,
        "path": str(path),
    }


def fetch_via_skill(
    url: str,
    workdir: Path,
    *,
    allow_asr: bool,
    dry_run: bool,
) -> dict[str, Any] | None:
    """Call video-transcribe skill. Softsub-first: --no-asr unless allow_asr."""
    tpath = workdir / "transcript.json"
    if tpath.is_file():
        return json.loads(tpath.read_text(encoding="utf-8"))
    if dry_run or not url:
        return None
    if not TRANSCRIBE.is_file():
        return None
    workdir.mkdir(parents=True, exist_ok=True)
    cmd = [
        sys.executable,
        str(TRANSCRIBE),
        url,
        "--out",
        str(workdir),
        "--lang",
        "en",
    ]
    if not allow_asr:
        cmd.append("--no-asr")
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0 or not tpath.is_file():
        return None
    return json.loads(tpath.read_text(encoding="utf-8"))


def resolve_transcript(
    row: dict[str, Any],
    *,
    allow_asr: bool,
    dry_run: bool,
    fetch_remote: bool,
) -> tuple[dict[str, Any] | None, str]:
    """Return (payload, source_label). Softsub / local first."""
    local = find_local_en_srt(row)
    if local is not None:
        return srt_to_payload(local, source="local_softsub"), f"local:{local}"

    # Existing catalog EN rel may already sit under work after prior attach
    en_rel = str(row.get("subtitle_en_rel") or "").strip()
    if en_rel:
        # mirrored layout tools/video/.work/ingest/subs/...
        guess = SUBS_CACHE / Path(en_rel).name
        # try last two path parts
        parts = Path(en_rel).parts
        if len(parts) >= 2:
            alt = WORK / "from_rel" / parts[-2] / parts[-1]
            if alt.is_file():
                return srt_to_payload(alt, source="catalog_rel_cache"), f"rel_cache:{alt}"
        if guess.is_file():
            return srt_to_payload(guess, source="catalog_rel_cache"), f"rel_cache:{guess}"

    if not fetch_remote:
        return None, "no_local_transcript"

    url = _watch_url(row)
    workdir = WORK / str(row.get("id") or row.get("external_id") or "item")
    payload = fetch_via_skill(url, workdir, allow_asr=allow_asr, dry_run=dry_run)
    if payload is None:
        return None, "fetch_failed"
    # also drop en.srt sibling if skill wrote vtt/srt
    for cand in workdir.glob("*.srt"):
        if "zh" in cand.name.lower():
            continue
        return srt_to_payload(cand, source="skill_softsub"), f"skill_srt:{cand}"
    return payload, "skill_transcript"


def decide_bucket(
    *,
    cls: Classification | None,
    stats: TranscriptStats | None,
    en_ok: bool,
    en_reason: str,
    latin_ratio: float,
    has_transcript: bool,
) -> tuple[str, str]:
    """keep | review | drop + reason."""
    if not has_transcript:
        return "review", "无可用英文字幕/转写，暂无法技能判别（待软字幕或确认后 ASR）"
    if not en_ok:
        return "drop", f"非英语内容证据：{en_reason}"
    assert cls is not None and stats is not None
    if stats.segment_count < 5:
        return "review", f"字幕段过少 ({stats.segment_count})"
    if cls.confidence < MIN_CONFIDENCE:
        return "review", f"置信度 {cls.confidence} < {MIN_CONFIDENCE}"
    if stats.quality in {"low", "degraded"}:
        return "review", f"字幕质量 {stats.quality}"
    return "keep", f"confidence={cls.confidence} latin={latin_ratio} level={cls.level}"


def apply_analysis_fields(
    row: dict[str, Any],
    *,
    cls: Classification,
    stats: TranscriptStats,
    content_language: str,
    transcript_source: str,
    decision: str,
    decision_reason: str,
    latin_ratio: float,
) -> dict[str, Any]:
    """Write fact-layer analysis only; do not touch subtitle OSS paths."""
    out = dict(row)
    prev_level = out.get("level")
    prev_skill = out.get("skill_tag")
    prev_topics = list(out.get("topic_tags") or [])

    # Prefer skill-derived topics but keep existing interest topic if skill only
    # returned daily_life and we already have a curated topic.
    topics = list(cls.topic_tags)
    if topics == ["daily_life"] and prev_topics:
        keep_prev = [t for t in prev_topics if t != "daily_life"]
        if keep_prev:
            topics = (keep_prev + topics)[:3]

    out["skill_tag"] = cls.skill_tag
    out["topic_tags"] = topics[:3]
    out["level"] = cls.level
    out["content_language"] = content_language
    out["classification"] = {
        "confidence": cls.confidence,
        "reasons": cls.reasons,
        "words_per_minute": round(stats.words_per_minute, 1),
        "segments": stats.segment_count,
        "transcript_quality": stats.quality,
        "transcript_source": transcript_source,
        "latin_ratio": latin_ratio,
        "decision": decision,
        "decision_reason": decision_reason,
        "analyzed_at": _now(),
        "prev_level": prev_level,
        "prev_skill_tag": prev_skill,
        "prev_topic_tags": prev_topics,
    }
    if stats.duration_sec and not out.get("duration_sec"):
        out["duration_sec"] = round(stats.duration_sec, 1)
    note = str(out.get("notes") or "")
    tag = "skill_ingest_analyzed"
    if tag not in note:
        out["notes"] = (note + f" | {tag}").strip(" |")
    return out


def select_rows(
    items: list[dict[str, Any]],
    *,
    loose_only: bool,
    bilibili_only: bool,
    missing_only: bool,
    prefer_short: bool,
    max_duration: float | None,
    limit: int | None,
    ids: set[str] | None,
) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for row in items:
        if not isinstance(row, dict):
            continue
        if ids:
            rid = str(row.get("id") or "")
            eid = str(row.get("external_id") or "")
            if rid not in ids and eid not in ids:
                continue
        if loose_only and not _is_loose(row):
            continue
        if bilibili_only and str(row.get("source_type") or "").lower() != "bilibili":
            continue
        if row.get("demo_only"):
            continue
        if missing_only and not _needs_analysis(row):
            continue
        dur = row.get("duration_sec")
        if max_duration is not None and dur is not None and float(dur) > max_duration:
            continue
        rows.append(row)

    def sort_key(r: dict[str, Any]) -> tuple:
        has_local = 0 if find_local_en_srt(r) else 1
        has_en_flag = 0 if (
            r.get("subtitle_en_rel") or str(r.get("en_status") or "").lower() == "ready"
        ) else 1
        dur = float(r.get("duration_sec") or 9e9)
        if prefer_short:
            return (has_local, has_en_flag, dur, str(r.get("id")))
        return (has_local, has_en_flag, str(r.get("id")))

    rows.sort(key=sort_key)
    if limit is not None and limit > 0:
        rows = rows[:limit]
    return rows


def analyze_row(
    row: dict[str, Any],
    *,
    allow_asr: bool,
    dry_run: bool,
    fetch_remote: bool,
) -> dict[str, Any]:
    payload, source = resolve_transcript(
        row, allow_asr=allow_asr, dry_run=dry_run, fetch_remote=fetch_remote
    )
    result: dict[str, Any] = {
        "id": row.get("id"),
        "external_id": row.get("external_id"),
        "title": row.get("title"),
        "prev_level": row.get("level"),
        "prev_skill_tag": row.get("skill_tag"),
        "prev_topic_tags": list(row.get("topic_tags") or []),
        "transcript_source": source,
        "duration_sec": row.get("duration_sec"),
    }
    if payload is None:
        decision, reason = decide_bucket(
            cls=None,
            stats=None,
            en_ok=False,
            en_reason="no transcript",
            latin_ratio=0.0,
            has_transcript=False,
        )
        result.update(
            {
                "decision": decision,
                "decision_reason": reason,
                "content_language": row.get("content_language") or "unknown",
            }
        )
        return result

    stats = _segments_stats(payload)
    # Prefer raw cue text for language check (includes non-latin)
    raw_text = " ".join(
        str(s.get("text") or "") for s in (payload.get("segments") or [])
    )
    en_ok, latin_ratio, en_reason = spoken_english_check(raw_text)
    hint = list(row.get("topic_tags") or [])
    cls = classify(stats, topic_hint=hint) if en_ok else None
    decision, reason = decide_bucket(
        cls=cls,
        stats=stats,
        en_ok=en_ok,
        en_reason=en_reason,
        latin_ratio=latin_ratio,
        has_transcript=True,
    )
    result.update(
        {
            "decision": decision,
            "decision_reason": reason,
            "latin_ratio": latin_ratio,
            "en_check": en_reason,
            "content_language": "en" if en_ok else "non_en",
            "segments": stats.segment_count,
            "wpm": round(stats.words_per_minute, 1),
            "transcript_quality": stats.quality,
        }
    )
    if cls is not None:
        result.update(
            {
                "level": cls.level,
                "skill_tag": cls.skill_tag,
                "topic_tags": cls.topic_tags,
                "confidence": cls.confidence,
                "reasons": cls.reasons,
            }
        )
    result["_stats"] = stats
    result["_cls"] = cls
    result["_payload_source"] = source
    return result


def render_confirm_md(report: dict[str, Any]) -> str:
    items = report.get("items") or []
    with_tx = sum(1 for x in items if x.get("confidence") is not None or x.get("latin_ratio") is not None)
    lines = [
        f"# Skill 入库确认清单 · {report.get('date')}",
        "",
        "> 顺序：分析 → **确认本清单** → 再补字幕。本文件不含 OSS 上传。",
        "",
        f"- analyzed: **{report.get('analyzed')}**",
        f"- transcript-backed: **{with_tx}**（其余因缺英文字幕进 review）",
        f"- keep: **{report['counts'].get('keep', 0)}**",
        f"- review: **{report['counts'].get('review', 0)}**",
        f"- drop: **{report['counts'].get('drop', 0)}**",
        f"- level changes: **{report.get('level_changes', 0)}**",
        f"- skill/tag changes: **{report.get('tag_changes', 0)}**",
        "",
        "## 请确认",
        "",
        "1. **KEEP**：同意写入正式兴趣供给（级别/标签已按字幕判别）。",
        "2. **REVIEW**：缺字幕或低置信——确认后可在本机补软字幕/ASR，再重跑 analyze。",
        "3. **DROP**：非英语证据充分，建议移出兴趣散片。",
        "4. 回复「确认 keep / 调整…」后，再跑 `attach-subs --push-oss`（本轮不做）。",
        "",
    ]
    for bucket in ("keep", "review", "drop"):
        items = [x for x in report.get("items") or [] if x.get("decision") == bucket]
        lines.append(f"## {bucket.upper()} ({len(items)})")
        lines.append("")
        if not items:
            lines.append("_empty_")
            lines.append("")
            continue
        for x in items:
            eid = x.get("external_id") or "-"
            title = (x.get("title") or "")[:60]
            lvl = x.get("level") or x.get("prev_level") or "?"
            skill = x.get("skill_tag") or x.get("prev_skill_tag") or "?"
            topics = ",".join(x.get("topic_tags") or x.get("prev_topic_tags") or [])
            conf = x.get("confidence")
            conf_s = f"{conf:.2f}" if isinstance(conf, (int, float)) else "-"
            lines.append(
                f"- `{eid}` · {lvl}/{skill} · [{topics}] · conf={conf_s} · "
                f"{x.get('decision_reason')}"
            )
            lines.append(f"  - id: `{x.get('id')}` · {title}")
        lines.append("")
    lines.append("## 重跑")
    lines.append("")
    lines.append("```bash")
    lines.append(
        "python3 tools/video/run_skill_ingest.py --prefer-short --limit 80 --write-catalog"
    )
    lines.append("python3 tools/video/ingest_video.py skill-analyze --prefer-short --limit 80")
    lines.append("```")
    lines.append("")
    return "\n".join(lines)


def run(args: argparse.Namespace) -> int:
    cat = _load_json(CATALOG)
    items = [x for x in (cat.get("items") or []) if isinstance(x, dict)]
    id_set = {s.strip() for s in (args.ids or []) if s.strip()} or None
    selected = select_rows(
        items,
        loose_only=not args.include_series,
        bilibili_only=not args.all_sources,
        missing_only=not args.reanalyze,
        prefer_short=args.prefer_short,
        max_duration=args.max_duration,
        limit=args.limit,
        ids=id_set,
    )
    print(
        f"selected={len(selected)} loose_bili_missing≈ "
        f"(prefer_short={args.prefer_short} fetch_remote={args.fetch_remote} "
        f"allow_asr={args.allow_asr} dry_run={args.dry_run})"
    )

    analyzed: list[dict[str, Any]] = []
    updated_rows: dict[str, dict[str, Any]] = {}
    review_entries: list[dict[str, Any]] = []
    level_changes = 0
    tag_changes = 0

    for row in selected:
        res = analyze_row(
            row,
            allow_asr=args.allow_asr,
            dry_run=args.dry_run,
            fetch_remote=args.fetch_remote,
        )
        stats = res.pop("_stats", None)
        cls = res.pop("_cls", None)
        analyzed.append(res)
        print(
            f"  [{res.get('decision')}] {res.get('external_id') or res.get('id')} "
            f"→ {res.get('level')}/{res.get('skill_tag')} "
            f"conf={res.get('confidence')} :: {res.get('decision_reason')}"
        )

        if cls is not None and stats is not None and res.get("decision") != "drop":
            new_row = apply_analysis_fields(
                row,
                cls=cls,
                stats=stats,
                content_language=str(res.get("content_language") or "en"),
                transcript_source=str(res.get("transcript_source") or ""),
                decision=str(res["decision"]),
                decision_reason=str(res["decision_reason"]),
                latin_ratio=float(res.get("latin_ratio") or 0),
            )
            updated_rows[str(row["id"])] = new_row
            if str(res.get("level")) != str(res.get("prev_level")):
                level_changes += 1
            if (
                str(res.get("skill_tag")) != str(res.get("prev_skill_tag"))
                or list(res.get("topic_tags") or []) != list(res.get("prev_topic_tags") or [])
            ):
                tag_changes += 1
        elif res.get("decision") == "drop" and cls is None:
            # still stamp content_language / classification decision for drops with transcript
            if stats is not None or res.get("content_language") == "non_en":
                stamped = dict(row)
                stamped["content_language"] = "non_en"
                stamped["classification"] = {
                    "decision": "drop",
                    "decision_reason": res.get("decision_reason"),
                    "latin_ratio": res.get("latin_ratio"),
                    "analyzed_at": _now(),
                    "transcript_source": res.get("transcript_source"),
                }
                updated_rows[str(row["id"])] = stamped

        if res.get("decision") == "review":
            review_entries.append(
                {
                    "id": res.get("id"),
                    "external_id": res.get("external_id"),
                    "reason": res.get("decision_reason"),
                    "confidence": res.get("confidence"),
                }
            )

    counts = Counter(x.get("decision") for x in analyzed)
    day = args.date or date.today().isoformat()
    report = {
        "generated_at": _now(),
        "date": day,
        "analyzed": len(analyzed),
        "counts": dict(counts),
        "level_changes": level_changes,
        "tag_changes": tag_changes,
        "write_catalog": bool(args.write_catalog and not args.dry_run),
        "subtitle_backfill": False,
        "note": "字幕补齐需用户确认 keep 后再跑 attach-subs；本报告不做 OSS 上传",
        "items": analyzed,
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    report_path = OUT_DIR / f"skill_ingest_report_{day}.json"
    md_path = OUT_DIR / f"skill_confirm_list_{day}.md"
    # strip non-jsonables already removed
    clean_items = []
    for x in analyzed:
        clean_items.append({k: v for k, v in x.items() if not k.startswith("_")})
    report["items"] = clean_items
    _save_json(report_path, report)
    md_path.write_text(render_confirm_md(report), encoding="utf-8")
    print(f"\nreport → {report_path}")
    print(f"confirm list → {md_path}")
    print(f"counts: {dict(counts)} level_changes={level_changes} tag_changes={tag_changes}")

    if args.write_catalog and not args.dry_run and updated_rows:
        new_items = []
        for row in items:
            rid = str(row.get("id") or "")
            new_items.append(updated_rows.get(rid, row))
        cat["items"] = new_items
        cat["generated_at"] = _now()
        if TAXONOMY.is_file():
            tax = _load_json(TAXONOMY)
            cat["taxonomy_version"] = tax.get("version")
        # light summary bump
        summary = dict(cat.get("summary") or {})
        summary["skill_ingest_last_run"] = _now()
        summary["skill_ingest_analyzed"] = len(updated_rows)
        cat["summary"] = summary
        _save_json(CATALOG, cat)
        print(f"wrote catalog fields for {len(updated_rows)} rows → {CATALOG}")
        if review_entries:
            _append_review(review_entries)
            print(f"review_queue += {len(review_entries)} → {REVIEW_QUEUE}")

    return 0


def self_check() -> int:
    sample = """1
00:00:00,000 --> 00:00:02,500
Hey, are you ready to order?

2
00:00:02,500 --> 00:00:05,000
Yes, can I get a coffee please?
"""
    segs = parse_srt_segments(sample)
    assert len(segs) == 2, segs
    payload = {"segments": segs * 15, "quality": {"status": "ok"}}
    stats = _segments_stats(payload)
    cls = classify(stats, topic_hint=["daily_life"])
    assert cls.skill_tag == "oral_scene", cls
    ok, ratio, _ = spoken_english_check("Hello world " * 20)
    assert ok and ratio > 0.9
    bad, _, reason = spoken_english_check("这是中文讲解内容" * 20)
    assert not bad, reason
    decision, _ = decide_bucket(
        cls=cls, stats=stats, en_ok=True, en_reason="ok", latin_ratio=1.0, has_transcript=True
    )
    assert decision in {"keep", "review"}
    print("self-check ok：srt parse / classify / english gate / bucket")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Skill-driven catalog analysis (confirm list; no subtitle push)"
    )
    ap.add_argument("--self-check", action="store_true")
    ap.add_argument("--dry-run", action="store_true", help="不写 catalog；不调远程转写")
    ap.add_argument("--write-catalog", action="store_true", help="把判别字段写回 catalog")
    ap.add_argument("--limit", type=int, default=None)
    ap.add_argument("--prefer-short", action="store_true", help="优先短片 + 本地软字幕")
    ap.add_argument("--max-duration", type=float, default=None, help="秒；过滤过长")
    ap.add_argument("--reanalyze", action="store_true", help="已有 classification 也重跑")
    ap.add_argument("--include-series", action="store_true", help="含 series/package")
    ap.add_argument("--all-sources", action="store_true", help="不限 bilibili")
    ap.add_argument(
        "--fetch-remote",
        action="store_true",
        help="本地无字幕时调用 video-transcribe（默认关，避免本轮批量拉字幕）",
    )
    ap.add_argument(
        "--allow-asr",
        action="store_true",
        help="允许 ASR 兜底（默认仅软字幕/平台轨）",
    )
    ap.add_argument("--ids", nargs="*", help="只分析指定 id / bvid")
    ap.add_argument("--date", default=None)
    return ap


def main(argv: list[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    if args.self_check:
        return self_check()
    # dry-run implies no remote unless explicitly fetch_remote
    if args.dry_run:
        args.fetch_remote = False
    return run(args)


if __name__ == "__main__":
    raise SystemExit(main())
