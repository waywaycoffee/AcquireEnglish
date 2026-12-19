#!/usr/bin/env python3
"""用真实英文字幕实测目录条目的等级/语速/口语指标（只读，不改 catalog）。

背景：`tools/video/topup_topics_to_20.py` / `execute_audit_swaps.py` 为了配平各等级
供给，曾把 `level` 当成「最稀缺格子」直接写进 catalog，违反 taxonomy 的
`level_measured_not_guessed`。本脚本把每条挂英文字幕的条目按真实字幕重算一遍，
产出可核对的测量文件，供 `reclassify_catalog.py` 写回。

在 API 服务器（ECS）上跑（需要 OSS_*，读 /opt/acquireenglish/services/api/.env）：
  cd /opt/acquireenglish/services/api
  .venv/bin/python /opt/acquireenglish/tools/video/measure_catalog_subs.py \
      --out /tmp/measured_levels.json

算法与 tools/subtitle/ingest_bilibili_beginner.py 的 measure()/a0_ok() 一致
（top-3000 覆盖率 + 平均词长 + 稀有词型率；A0 走短句/慢速/词型上限结构规则）。
"""

from __future__ import annotations

import argparse
import json
import os
import re
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
from pathlib import Path

_HERE = Path(__file__).resolve()
REPO = _HERE.parents[2] if len(_HERE.parents) > 2 else Path("/opt/acquireenglish")
API = Path("/opt/acquireenglish/services/api")
MEDIA = API / "media"
CATALOG = REPO / "services" / "api" / "data" / "video_classified_catalog.json"
FREQ_CANDIDATES = (
    API / "data" / "english_freq_top3000.txt",
    REPO / "apps" / "mobile" / "assets" / "dictionary" / "english_freq_top3000.txt",
)
TOKEN_RE = re.compile(r"[A-Za-z']+")
FUNCTION_WORDS = {
    "the", "a", "an", "and", "to", "of", "you", "i", "is", "it", "that",
    "in", "we", "this", "he", "she", "they", "was", "are", "be", "have",
}


def load_words() -> set[str]:
    for path in FREQ_CANDIDATES:
        if path.is_file():
            return {w.strip().lower() for w in path.read_text(encoding="utf-8", errors="ignore").splitlines() if w.strip()}
    raise SystemExit("english_freq_top3000.txt 不存在，无法实测等级")


def parse_srt(text: str) -> list[dict]:
    cues: list[dict] = []
    for block in re.split(r"\n\s*\n", (text or "").replace("\r\n", "\n").strip()):
        lines = [ln for ln in block.splitlines() if ln.strip()]
        if len(lines) < 3 or "-->" not in lines[1]:
            continue
        start, end = [x.strip() for x in lines[1].split("-->", 1)]
        cues.append({"start": start, "end": end, "text": " ".join(lines[2:]).strip()})
    return cues


def _sec(ts: str) -> float:
    ts = ts.replace(",", ".")
    parts = ts.split(":")
    try:
        nums = [float(x) for x in parts[-3:]]
    except ValueError:
        return 0.0
    if len(nums) == 3:
        return nums[0] * 3600 + nums[1] * 60 + nums[2]
    if len(nums) == 2:
        return nums[0] * 60 + nums[1]
    return nums[0] if nums else 0.0


def srt_seconds(srt: str) -> float:
    cues = parse_srt(srt)
    return _sec(cues[-1]["end"]) if cues else 0.0


def measure(srt: str, words: set[str]) -> dict:
    """与 ingest_bilibili_beginner.measure 同口径；额外带 top_tokens 供题材复核。"""
    cues = parse_srt(srt)
    if not cues:
        return {"ok": False, "reason": "empty_srt"}
    all_tokens: list[str] = []
    per_sent: list[int] = []
    question_count = 0
    for cue in cues:
        toks = [t.lower() for t in TOKEN_RE.findall(cue["text"])]
        all_tokens += toks
        if "?" in cue["text"] or "？" in cue["text"]:
            question_count += 1
        for sent in re.split(r"[.!?,;:\u3002\uff01\uff1f\uff0c\uff1b\uff1a]+", cue["text"]):
            w = TOKEN_RE.findall(sent)
            if w:
                per_sent.append(len(w))
    total = len(all_tokens)
    if total < 20:
        return {"ok": False, "reason": f"too_few_words:{total}", "word_count": total}
    types = Counter(all_tokens)
    coverage = sum(1 for t in all_tokens if t in words) / total
    avg_len = sum(len(t) for t in all_tokens) / total
    rare_rate = sum(1 for t in types if t not in words) / len(types)
    score = coverage
    if avg_len >= 5.8:
        score -= 0.03
    if avg_len >= 6.4:
        score -= 0.03
    if rare_rate >= 0.35:
        score -= 0.03
    if rare_rate >= 0.45:
        score -= 0.04
    if score >= 0.96:
        level = "A1"
    elif score >= 0.92:
        level = "A2"
    elif score >= 0.86:
        level = "B1"
    elif score >= 0.80:
        level = "B2"
    elif score >= 0.72:
        level = "C1"
    else:
        level = "C2"
    duration = srt_seconds(srt)
    wpm = total / (duration / 60) if duration > 30 else 0.0
    function_rate = sum(1 for t in all_tokens if t in FUNCTION_WORDS) / total
    top_tokens = [w for w, _ in types.most_common(80) if w not in FUNCTION_WORDS][:40]
    return {
        "ok": True,
        "level": level,
        "coverage": round(coverage, 3),
        "score": round(score, 3),
        "avg_words_per_cue": round(sum(per_sent) / len(per_sent), 1),
        "avg_token_len": round(avg_len, 2),
        "rare_type_rate": round(rare_rate, 3),
        "duration_sec": round(duration, 1) if duration else None,
        "words_per_min": round(wpm, 1),
        "function_rate": round(function_rate, 3),
        "cue_count": len(cues),
        "word_count": total,
        "type_count": len(types),
        "question_cue_rate": round(question_count / len(cues), 3),
        "top_tokens": top_tokens,
        "sample": " ".join(c["text"] for c in cues[:12])[:300],
    }


def a0_ok(m: dict, clip_dur: float | None) -> bool:
    """A0 结构规则，与 ingest_bilibili_beginner.a0_ok 一致。"""
    dur = clip_dur or m.get("duration_sec") or 0
    minutes = max(dur, 60) / 60
    type_cap = max(60.0, 12.0 * minutes)
    return (
        m.get("avg_words_per_cue", 99) <= 5
        # 语速未知（总时长 ≤30s 时记为 0）不能当成"慢速"放行
        and 0 < (m.get("words_per_min") or 0) <= 100
        and (m.get("type_count") or 999) <= type_cap
        and 60 <= dur <= 600
    )


def _read_env_into_environ() -> None:
    env = API / ".env"
    if not env.is_file():
        return
    for line in env.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def _fetch_one(rel: str) -> tuple[bytes | None, str]:
    local = MEDIA / rel
    if local.is_file():
        return local.read_bytes(), "local"
    from app.services.oss_storage import get_bytes

    try:
        return get_bytes(rel), "oss"
    except Exception as exc:  # noqa: BLE001
        return None, f"missing:{type(exc).__name__}"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", default=str(CATALOG))
    ap.add_argument("--out", default="/tmp/measured_levels.json")
    ap.add_argument("--workers", type=int, default=16)
    args = ap.parse_args()

    if API.is_dir():
        os.chdir(API)
        import sys

        if str(API) not in sys.path:
            sys.path.insert(0, str(API))
    _read_env_into_environ()

    words = load_words()
    data = json.loads(Path(args.catalog).read_text(encoding="utf-8"))
    rows = [it for it in data.get("items") or [] if it.get("subtitle_en_rel")]

    cache: dict[str, tuple[bytes | None, str]] = {}
    unique_rels = sorted({it["subtitle_en_rel"] for it in rows})
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        futs = {pool.submit(_fetch_one, rel): rel for rel in unique_rels}
        for fut in as_completed(futs):
            cache[futs[fut]] = fut.result()

    out: dict[str, dict] = {}
    stats = Counter()
    for it in rows:
        rel = it["subtitle_en_rel"]
        raw, src = cache.get(rel, (None, "missing"))
        key = it.get("id") or it.get("external_id") or rel
        if raw is None:
            stats[src] += 1
            out[key] = {"ok": False, "reason": src, "subtitle_en_rel": rel}
            continue
        try:
            text = raw.decode("utf-8", errors="ignore")
        except Exception:  # noqa: BLE001
            text = raw.decode("utf-8", errors="ignore")
        m = measure(text, words)
        m["subtitle_en_rel"] = rel
        m["source"] = src
        if m.get("ok"):
            m["a0"] = a0_ok(m, it.get("duration_sec"))
            stats["measured"] += 1
        else:
            stats["parse_fail"] += 1
        out[key] = m

    payload = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "catalog": args.catalog,
        "total_rows": len(rows),
        "summary": dict(stats),
        "items": out,
    }
    Path(args.out).write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({"total_rows": len(rows), "summary": dict(stats), "out": args.out}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())