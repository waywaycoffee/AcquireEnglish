#!/usr/bin/env python3
"""每日视频入库：白名单 → skill 转写/判别 → 事实层条目 → 门禁。

设计口径见：
- docs/product/skill-driven-video-oss-ingest-prd.md（V1.1，事实层与字幕策略）
- docs/product/video-channel-automation-workflow.md（S0–S9 时序）

与 build_classified_video_catalog.py 的关系：本脚本只产出**新增条目的补丁**
（patch），不重写整份清单；整份清单仍由 build_classified_video_catalog.py 生成，
再用 video_pipeline_status.py --strict 做断言。

判别（classification）分工：
- 字幕：调用 .agents/skills/video-transcribe/scripts/fetch_transcript.py
  （平台轨 → 自动轨 → 本机 Whisper；缺字幕不阻塞入库）
- 画面：仅当条目声明 needs_visual=true 时提示走 video-keyframes，
  口播/访谈类不抽帧（skill 原文：speech-only video is not worth framing）
- 事实层：本脚本按语速、句长、对话占比、题材词表打 skill_tag / topic_tags / level；
  置信度 < 0.7 进人工队列

用法：
  python3 tools/video/daily_video_ingest.py --self-check          # 规则自检，不联网
  python3 tools/video/daily_video_ingest.py --dry-run             # 只读计划，不下载
  python3 tools/video/daily_video_ingest.py                       # 拉字幕 + 判别 + 出补丁
  python3 tools/video/daily_video_ingest.py --merge-into services/api/data/video_classified_catalog.json
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLAN = ROOT / "tools" / "video" / "data" / "daily_plan.json"
OUT_DIR = ROOT / "tools" / "video" / "out"
WORK_DIR = ROOT / "tools" / "video" / ".work"
TRANSCRIBE = (
    ROOT / ".agents" / "skills" / "video-transcribe" / "scripts" / "fetch_transcript.py"
)
REVIEW_QUEUE = ROOT / "tools" / "video" / "data" / "review_queue.json"

MIN_CONFIDENCE = 0.7
MAX_TOPICS = 3

TOPIC_RULES: dict[str, tuple[str, ...]] = {
    "travel": ("travel", "trip", "airport", "hotel", "flight", "vacation", "tourist"),
    "film": ("movie", "film", "episode", "series", "sitcom", "actor", "scene"),
    "gaming": ("game", "gaming", "minecraft", "player", "level up", "speedrun"),
    "campus": ("school", "campus", "student", "teacher", "class", "university"),
    "workplace": ("job", "office", "interview", "boss", "meeting", "salary", "career"),
    "tech": ("computer", "technology", "robot", "internet", "app", "ai", "software"),
    "news": ("news", "report", "government", "economy", "election", "breaking"),
    "daily_life": ("breakfast", "neighbor", "shopping", "weather", "family", "cook"),
}

EXPLAIN_MARKERS = (
    "means",
    "for example",
    "the word",
    "grammar",
    "pronounce",
    "sentence",
    "listen and repeat",
    "notice that",
)


@dataclass
class TranscriptStats:
    """从 transcript.json 抽出的可判定信号。"""

    segment_count: int = 0
    word_count: int = 0
    duration_sec: float = 0.0
    short_segment_ratio: float = 0.0
    question_ratio: float = 0.0
    avg_words_per_sentence: float = 0.0
    text: str = ""
    quality: str = "unknown"

    @property
    def words_per_minute(self) -> float:
        if self.duration_sec <= 0:
            return 0.0
        return self.word_count / (self.duration_sec / 60.0)


@dataclass
class Classification:
    skill_tag: str
    topic_tags: list[str]
    level: str
    confidence: float
    reasons: list[str] = field(default_factory=list)


def _segments_stats(payload: dict) -> TranscriptStats:
    segs = payload.get("segments") or []
    quality = str((payload.get("quality") or {}).get("status") or "unknown")
    words: list[str] = []
    short = 0
    questions = 0
    spans: list[float] = []
    for seg in segs:
        text = str(seg.get("text") or "").strip()
        if not text:
            continue
        w = re.findall(r"[A-Za-z']+", text)
        words.extend(w)
        if len(w) <= 6:
            short += 1
        if text.endswith("?"):
            questions += 1
        try:
            spans.append(float(seg.get("end") or 0.0))
        except (TypeError, ValueError):
            pass
    n = max(1, len(segs))
    duration = max(spans) if spans else 0.0
    sentences = max(1, len(segs))
    return TranscriptStats(
        segment_count=len(segs),
        word_count=len(words),
        duration_sec=duration,
        short_segment_ratio=short / n,
        question_ratio=questions / n,
        avg_words_per_sentence=len(words) / sentences,
        text=" ".join(words).lower(),
        quality=quality,
    )


def _level_from_speed(stats: TranscriptStats) -> tuple[str, str]:
    wpm = stats.words_per_minute
    if wpm <= 0:
        return "A2", "无时长信息，按 A2 兜底"
    if wpm < 95:
        return ("A1" if stats.avg_words_per_sentence < 7 else "A2"), f"语速 {wpm:.0f} wpm 偏慢"
    if wpm < 120:
        return "A2", f"语速 {wpm:.0f} wpm 慢速"
    if wpm < 145:
        return "B1", f"语速 {wpm:.0f} wpm 常速"
    if wpm < 170:
        return "B2", f"语速 {wpm:.0f} wpm 偏快"
    return "C1", f"语速 {wpm:.0f} wpm 快速母语"


def _kw_hit(text: str, keyword: str) -> bool:
    """短词按词边界匹配，避免 app 命中 apples、ai 命中 said。"""
    kw = keyword.strip().lower()
    if not kw:
        return False
    if " " in kw:
        return kw in text
    return re.search(rf"\b{re.escape(kw)}\b", text) is not None


def _topics(stats: TranscriptStats, hint: list[str]) -> list[str]:
    hits: list[str] = []
    for tid, kws in TOPIC_RULES.items():
        if any(_kw_hit(stats.text, k) for k in kws):
            hits.append(tid)
    for h in hint:
        key = str(h).strip().lower()
        if key and key in TOPIC_RULES and key not in hits:
            hits.insert(0, key)
    return hits[:MAX_TOPICS] or ["daily_life"]


def _skill_tag(stats: TranscriptStats) -> tuple[str, list[str]]:
    reasons: list[str] = []
    if any(m in stats.text for m in EXPLAIN_MARKERS):
        reasons.append("出现讲解/示范用语（means / for example / listen and repeat 等）")
        return "listening_explain", reasons
    if stats.short_segment_ratio >= 0.55 and stats.question_ratio >= 0.08:
        reasons.append(
            f"短句占比 {stats.short_segment_ratio:.0%}、疑问句 {stats.question_ratio:.0%}，判定对话场景"
        )
        return "oral_scene", reasons
    if stats.segment_count >= 40 and stats.short_segment_ratio >= 0.4:
        reasons.append("分句密、单句短，适合跟读")
        return "shadowing", reasons
    reasons.append("默认按口播场景处理（无更强信号）")
    return "oral_scene", reasons


def classify(
    stats: TranscriptStats, *, topic_hint: list[str] | None = None
) -> Classification:
    level, level_reason = _level_from_speed(stats)
    skill, skill_reasons = _skill_tag(stats)
    topics = _topics(stats, topic_hint or [])

    conf = 0.45
    reasons = [level_reason, *skill_reasons]
    if stats.quality == "ok":
        conf += 0.2
        reasons.append("字幕质量 ok")
    elif stats.quality in {"low", "degraded"}:
        conf -= 0.15
        reasons.append(f"字幕质量 {stats.quality}，降权")
    if stats.segment_count >= 30:
        conf += 0.15
        reasons.append(f"{stats.segment_count} 段，样本充足")
    else:
        conf -= 0.2
        reasons.append(f"仅 {stats.segment_count} 段，样本偏少")
    if topics != ["daily_life"]:
        conf += 0.1
        reasons.append("题材词命中：" + "/".join(topics))
    conf = round(min(0.95, max(0.05, conf)), 2)
    return Classification(skill, topics, level, conf, reasons)


SOURCE_TYPES = {"oss", "bilibili", "youtube", "openlist"}


def _entry_from_item(item: dict, cls: Classification, stats: TranscriptStats) -> dict:
    source_type = str(item.get("source_type") or "oss").strip().lower()
    if source_type not in SOURCE_TYPES:
        raise ValueError(f"source_type 非法：{source_type}")
    external_id = str(item.get("external_id") or "").strip() or None
    video_rel = str(item.get("video_rel") or "").strip() or None
    if source_type == "oss" and not video_rel:
        raise ValueError("oss 片源必须有 video_rel")
    if source_type != "oss" and not external_id:
        raise ValueError(f"{source_type} 片源必须有 external_id（bvid / videoId / 路径 hash）")
    series_id = (item.get("series_id") or "").strip() or None
    package_id = (item.get("package_id") or "").strip() or None
    if series_id and package_id:
        raise ValueError("series_id 与 package_id 只能二选一")
    license_status = (item.get("license_status") or "review").strip()
    if license_status not in {"cleared", "review"}:
        raise ValueError(f"license_status 非法：{license_status}")
    langs = []
    if stats.segment_count > 0:
        langs.append("en")
    return {
        "id": item["id"],
        "title": item.get("title") or "",
        "author": item.get("author") or "",
        "skill_tag": cls.skill_tag,
        "topic_tags": cls.topic_tags,
        "series_id": series_id,
        "episode": item.get("episode"),
        "package_id": package_id,
        "level": cls.level,
        "subtitle_langs": langs,
        "en_status": "ready" if "en" in langs else "pending",
        "zh_status": "pending" if "en" in langs else "missing",
        "license_status": license_status,
        "source_type": source_type,
        "external_id": external_id,
        "playback_kind": "oss" if source_type == "oss" else "resolve",
        "video_rel": video_rel,
        "cover_rel": item.get("cover_rel") or f"covers/{source_type}/{item['id']}.jpg",
        "cover_url": item.get("cover_url"),
        "duration_sec": round(stats.duration_sec, 1) or item.get("duration_sec"),
        "source": "daily_ingest",
        "catalog_ready": license_status == "cleared"
        and bool(video_rel if source_type == "oss" else external_id),
        "derived_channels": (
            ["learn"] if package_id else (["follow"] if series_id else ["interest", "recommend"])
        ),
        "classification": {
            "confidence": cls.confidence,
            "reasons": cls.reasons,
            "words_per_minute": round(stats.words_per_minute, 1),
            "segments": stats.segment_count,
            "transcript_quality": stats.quality,
        },
    }


def _load_plan() -> dict:
    if not PLAN.exists():
        raise SystemExit(f"缺少计划文件：{PLAN}")
    return json.loads(PLAN.read_text(encoding="utf-8"))


def _transcript_for(item: dict, *, dry_run: bool) -> dict | None:
    workdir = WORK_DIR / str(item["id"])
    tpath = workdir / "transcript.json"
    if tpath.exists():
        return json.loads(tpath.read_text(encoding="utf-8"))
    if dry_run:
        return None
    if not TRANSCRIBE.exists():
        raise SystemExit(f"缺少转写 skill：{TRANSCRIBE}")
    workdir.mkdir(parents=True, exist_ok=True)
    cmd = [
        sys.executable,
        str(TRANSCRIBE),
        item["url"],
        "--out",
        str(workdir),
        "--lang",
        item.get("lang") or "en",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        return None
    return json.loads(tpath.read_text(encoding="utf-8")) if tpath.exists() else None


def _append_review(entries: list[dict]) -> None:
    if not entries:
        return
    existing: list[dict] = []
    if REVIEW_QUEUE.exists():
        try:
            existing = json.loads(REVIEW_QUEUE.read_text(encoding="utf-8")).get("items") or []
        except json.JSONDecodeError:
            existing = []
    seen = {str(x.get("id")) for x in existing}
    for e in entries:
        if str(e.get("id")) not in seen:
            existing.append(e)
    REVIEW_QUEUE.parent.mkdir(parents=True, exist_ok=True)
    REVIEW_QUEUE.write_text(
        json.dumps(
            {"updated_at": datetime.now(timezone.utc).isoformat(), "items": existing},
            indent=2,
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )


def run(*, dry_run: bool, day: str, merge_into: Path | None) -> int:
    plan = _load_plan()
    items = plan.get("items") or []
    if not items:
        print("计划里没有条目，今天不需要入库。")
        return 0

    accepted: list[dict] = []
    pending: list[dict] = []
    for item in items:
        payload = _transcript_for(item, dry_run=dry_run)
        if payload is None:
            if dry_run:
                print(f"[dry-run] {item['id']} 未转写，跳过判别")
                continue
            review = {
                "id": item["id"],
                "reason": "转写失败或缺字幕，需人工/重试",
                "url": item.get("url"),
            }
            pending.append(review)
            continue
        stats = _segments_stats(payload)
        cls = classify(stats, topic_hint=item.get("topic_hint") or [])
        try:
            entry = _entry_from_item(item, cls, stats)
        except ValueError as exc:
            pending.append({"id": item.get("id"), "reason": str(exc)})
            continue
        if cls.confidence < MIN_CONFIDENCE:
            entry["review_reason"] = f"置信度 {cls.confidence} 低于 {MIN_CONFIDENCE}"
            pending.append(entry)
            continue
        accepted.append(entry)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    patch = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "date": day,
        "taxonomy_version": plan.get("taxonomy_version") or "v1",
        "accepted": accepted,
        "pending_review": pending,
    }
    patch_path = OUT_DIR / f"daily_patch_{day}.json"
    patch_path.write_text(json.dumps(patch, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"补丁写入 {patch_path}：通过 {len(accepted)} 条，待审 {len(pending)} 条")

    if not dry_run:
        _append_review([p for p in pending if "skill_tag" in p or "reason" in p])

    if merge_into and accepted:
        target = Path(merge_into)
        if not target.exists():
            raise SystemExit(f"目标清单不存在：{target}")
        catalog = json.loads(target.read_text(encoding="utf-8"))
        rows = catalog.get("items") or []
        by_id = {str(r.get("id")): r for r in rows}
        for e in accepted:
            by_id[str(e["id"])] = {**by_id.get(str(e["id"]), {}), **e}
        catalog["items"] = list(by_id.values())
        catalog["generated_at"] = datetime.now(timezone.utc).isoformat()
        target.write_text(json.dumps(catalog, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"已合并进 {target}")

    return 0


def self_check() -> int:
    """离线规则自检：不依赖网络与 OSS。"""
    dialogue = {
        "quality": {"status": "ok"},
        "segments": [
            {"start": i * 3.0, "end": i * 3.0 + 2.5, "text": txt}
            for i, txt in enumerate(
                [
                    "Hey, are you ready to order?",
                    "Yes, can I get a coffee please?",
                    "Sure, anything else?",
                    "No thanks, that's all.",
                ]
                * 10
            )
        ],
    }
    explain = {
        "quality": {"status": "ok"},
        "segments": [
            {"start": i * 5.0, "end": i * 5.0 + 4.0,
             "text": txt}
            for i, txt in enumerate(
                ["The word means a small amount.", "For example, she barely spoke."] * 20
            )
        ],
    }
    d_stats = _segments_stats(dialogue)
    d_cls = classify(d_stats, topic_hint=["daily_life"])
    assert d_cls.skill_tag == "oral_scene", d_cls
    assert d_cls.confidence >= MIN_CONFIDENCE, d_cls
    e_cls = classify(_segments_stats(explain))
    assert e_cls.skill_tag == "listening_explain", e_cls
    slow = _segments_stats(
        {"quality": {"status": "ok"},
         "segments": [{"start": 0, "end": 60, "text": "I like apples."}]}
    )
    assert classify(slow).level == "A1", classify(slow)
    print("self-check ok：对话→oral_scene，讲解→listening_explain，慢速→A1")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="每日视频入库（skill 驱动判别）")
    ap.add_argument("--dry-run", action="store_true", help="只读计划，不下载不转写")
    ap.add_argument("--date", default=date.today().isoformat())
    ap.add_argument("--merge-into", type=Path, default=None)
    ap.add_argument("--self-check", action="store_true")
    args = ap.parse_args()
    if args.self_check:
        return self_check()
    return run(dry_run=args.dry_run, day=args.date, merge_into=args.merge_into)


if __name__ == "__main__":
    raise SystemExit(main())