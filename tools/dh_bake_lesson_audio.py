"""Pre-bake digital-human lesson lines with the persona voice.

Thin CLI over ``app.services.dh_voice_bake`` (single implementation): the same
code runs automatically whenever a new basic lesson is saved, so a lesson is
already voiced before the learner opens it.

Run on ECS:
  cd /opt/acquireenglish/services/api && PYTHONPATH=. .venv/bin/python \
      /opt/acquireenglish/tools/dh_bake_lesson_audio.py --limit 1 --dry-run
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

DEFAULT_ROOTS = [
    "/opt/acquireenglish/services/api/data/dh_scripts",
    "/opt/acquireenglish/services/api/media/basic_lessons/scripts",
]
MIN_LINE = 4


def _iter_files(roots: list[str]) -> list[Path]:
    files: list[Path] = []
    for root in roots:
        files.extend(sorted(Path(root).glob("*.json")))
    return [f for f in files if ".bak" not in f.name]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--voice", default="")
    ap.add_argument("--persona", default="")
    ap.add_argument("--roots", nargs="*", default=DEFAULT_ROOTS)
    ap.add_argument("--limit", type=int, default=0, help="bake at most N scripts (0 = all)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--force", action="store_true", help="re-synthesize even when a key is set")
    args = ap.parse_args(argv)

    from app.services import dh_voice_bake as bake

    voice = args.voice or bake.DEFAULT_VOICE
    persona = args.persona or bake.DEFAULT_PERSONA
    files = _iter_files(args.roots)
    if args.limit:
        files = files[: args.limit]
    print(f"待处理脚本 {len(files)} 个，音色={voice} 人设={persona} dry={args.dry_run}", flush=True)

    total_made = total_skip = 0
    for path in files:
        payload = json.loads(path.read_text(encoding="utf-8"))
        t0 = time.time()
        print(f"[{path.name}]", flush=True)
        if args.dry_run:
            pending = 0
            for seg in payload.get("segments") or []:
                if not isinstance(seg, dict):
                    continue
                narration = str(seg.get("narration") or "").strip()
                demo = str(seg.get("demo_text") or "").strip()
                if len(narration) >= MIN_LINE and not seg.get("narration_audio_url"):
                    pending += 1
                if (
                    len(demo) >= MIN_LINE
                    and demo != narration
                    and not bake._skip_demo(seg)
                    and not seg.get("demo_audio_url")
                ):
                    pending += 1
            print(f"  待生成 {pending} 条", flush=True)
            continue
        made, skipped = bake.bake_script_payload(payload, voice=voice, persona=persona, force=args.force)
        if made:
            bak = path.with_suffix(path.suffix + ".bak-bake")
            if not bak.exists():
                bak.write_text(
                    json.dumps(json.loads(path.read_text(encoding="utf-8")), ensure_ascii=False, indent=2),
                    encoding="utf-8",
                )
            path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        total_made += made
        total_skip += skipped
        print(f"  生成 {made} 跳过 {skipped} 用时 {time.time() - t0:.1f}s", flush=True)

    print(f"合计：生成 {total_made} 条，跳过 {total_skip} 条", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
