"""Translate an existing EN SRT into ZH without touching ECS or OSS.

Usage:
  python translate_srt_only.py <en.srt> <zh.srt> --llm-model ae-qwen3:8b-q5km

Reuses translate() from backfill_oss_missing_subs so the prompt/validation
logic stays in one place. Useful when SSH to ECS is unavailable but the EN
subtitles are already on disk.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from backfill_oss_missing_subs import (  # noqa: E402
    DEFAULT_LLM,
    _cues_from_srt,
    log,
    translate,
    write_srt,
)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("en_srt", type=Path)
    ap.add_argument("zh_srt", type=Path)
    ap.add_argument("--llm-base", default=DEFAULT_LLM)
    ap.add_argument("--llm-model", default="ae-qwen3:8b-q5km")
    args = ap.parse_args()

    cues = _cues_from_srt(args.en_srt)
    if not cues:
        log(f"EN 字幕为空或无法解析：{args.en_srt}")
        return 1
    log(f"读到 {len(cues)} 条 EN 字幕，开始译制")
    zh = translate(cues, base=args.llm_base, model_name=args.llm_model)
    fallback = sum(1 for c in zh if not any("\u4e00" <= ch <= "\u9fff" for ch in c["text"]))
    write_srt(args.zh_srt, zh)
    log(f"写出 {args.zh_srt}（{len(zh)} 条，未译 {fallback} 条）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
