#!/usr/bin/env python3
"""Run ON ECS: DeepSeek en2zh for catalog items whose zh softsub is pending.

Reads EN SRT from OSS (subtitle_en_rel), translates with the ECS key
(`ecs_deepseek_translate_srt.py` must be in the same dir, e.g. /tmp),
puts `{stem}.zh.srt` next to it on OSS, writes {id: zh_rel} to --out.

  cd /opt/acquireenglish/services/api && PYTHONPATH=. .venv/bin/python \
     /tmp/translate_pending_zh_ecs.py --ids /tmp/zh_ids.json --out /tmp/zh_map.json
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, "/tmp")

import ecs_deepseek_translate_srt as ds  # noqa: E402
from app.services import oss_storage  # noqa: E402

CATALOG = Path("/opt/acquireenglish/services/api/data/video_classified_catalog.json")
ENV = Path("/opt/acquireenglish/services/api/.env")


def zh_rel_for(en_rel: str) -> str:
    if en_rel.endswith(".en.srt"):
        return en_rel[: -len(".en.srt")] + ".zh.srt"
    if en_rel.endswith("/en.srt"):
        return en_rel[: -len("en.srt")] + "zh.srt"
    return en_rel.rsplit(".", 1)[0] + ".zh.srt"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ids", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument(
        "--en-local-dir",
        type=Path,
        default=None,
        help="Dir with {id}.en.srt to upload first (items lacking subtitle_en_rel); "
        "needs --rels",
    )
    ap.add_argument(
        "--rels",
        type=Path,
        default=None,
        help='JSON {id: en_rel} used with --en-local-dir (put EN to OSS, then translate)',
    )
    args = ap.parse_args()

    env = ds.load_env(ENV)
    key = os.environ.get("DEEPSEEK_API_KEY") or env.get("DEEPSEEK_API_KEY") or ""
    if not key:
        raise SystemExit("no DEEPSEEK_API_KEY on ECS")
    base = env.get("DEEPSEEK_BASE_URL") or "https://api.deepseek.com"
    model = env.get("DEEPSEEK_MODEL") or "deepseek-chat"

    want = set(json.loads(args.ids.read_text()))
    cat = json.loads(CATALOG.read_text(encoding="utf-8"))
    items = [i for i in cat["items"] if i["id"] in want]
    ok: dict[str, str] = {}
    fail: dict[str, str] = {}
    rels: dict[str, str] = json.loads(args.rels.read_text()) if args.rels else {}
    for it in items:
        iid = it["id"]
        en_rel = str(it.get("subtitle_en_rel") or "") or rels.get(iid, "")
        if args.en_local_dir and iid in rels:
            local_en = args.en_local_dir / f"{iid}.en.srt"
            if local_en.is_file() and not oss_storage.object_exists(en_rel):
                oss_storage.put_bytes(
                    en_rel, local_en.read_bytes(), content_type="application/x-subrip"
                )
                print("put en", iid, en_rel, flush=True)
        try:
            if not en_rel:
                raise RuntimeError("no subtitle_en_rel")
            zh_rel = zh_rel_for(en_rel)
            if oss_storage.object_exists(zh_rel):
                ok[iid] = zh_rel
                print("skip(existing)", iid, flush=True)
                continue
            text = oss_storage.get_bytes(en_rel).decode("utf-8", errors="ignore")
            cues = ds.parse_srt(text)
            if not cues:
                raise RuntimeError("empty en cues")
            out = ds.translate_cues(
                cues, direction="en2zh", key=key, base=base, model=model, batch=20
            )
            with tempfile.TemporaryDirectory() as td:
                p = Path(td) / "zh.srt"
                ds.write_srt(p, out)
                data = p.read_bytes()
            oss_storage.put_bytes(zh_rel, data, content_type="application/x-subrip")
            ok[iid] = zh_rel
            print("ok", iid, len(out), flush=True)
        except Exception as exc:  # noqa: BLE001
            fail[iid] = f"{type(exc).__name__}: {str(exc)[:200]}"
            print("FAIL", iid, fail[iid], flush=True)
    args.out.write_text(json.dumps({"ok": ok, "fail": fail}, ensure_ascii=False, indent=2))
    print("done ok", len(ok), "fail", len(fail), flush=True)
    return 0 if not fail else 1


if __name__ == "__main__":
    raise SystemExit(main())
