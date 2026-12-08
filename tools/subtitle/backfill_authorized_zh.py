#!/usr/bin/env python3
"""在 ECS 上补授权区的中文轨：英文 SRT 已存在但 subtitle_zh_rel 为空。

流程：从 OSS 取 en.srt → DeepSeek 逐条翻成中文 → 上传 `<id>.zh.srt` →
回写 authorized_channel_videos.json 的 subtitle_zh_rel。

用法（ECS）：
  python3 backfill_authorized_zh.py --only-missing
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ecs_deepseek_translate_srt import (  # noqa: E402
    deepseek_chat,
    load_env,
    parse_srt,
    translate_cues,
    write_srt,
    log,
)

import oss2  # noqa: E402


def bucket_from_env(env: dict[str, str]) -> oss2.Bucket:
    ak = os.environ.get("OSS_ACCESS_KEY_ID") or env.get("OSS_ACCESS_KEY_ID", "")
    sk = os.environ.get("OSS_ACCESS_KEY_SECRET") or env.get("OSS_ACCESS_KEY_SECRET", "")
    ep = os.environ.get("OSS_ENDPOINT") or env.get("OSS_ENDPOINT", "oss-cn-guangzhou.aliyuncs.com")
    name = os.environ.get("OSS_BUCKET") or env.get("OSS_BUCKET", "acquireenglish")
    if not ak or not sk:
        raise SystemExit("no OSS credentials in env/.env")
    return oss2.Bucket(oss2.AuthV4(ak, sk), ep, name, region="cn-guangzhou")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", type=Path, default=Path("/opt/acquireenglish/services/api/data/authorized_channel_videos.json"))
    ap.add_argument("--env-file", type=Path, default=Path("/opt/acquireenglish/services/api/.env"))
    ap.add_argument("--batch", type=int, default=20)
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()

    env = load_env(args.env_file)
    key = os.environ.get("DEEPSEEK_API_KEY") or env.get("DEEPSEEK_API_KEY", "")
    if not key:
        raise SystemExit("no DEEPSEEK_API_KEY")
    base = env.get("DEEPSEEK_BASE_URL") or "https://api.deepseek.com"
    model = env.get("DEEPSEEK_MODEL") or "deepseek-chat"
    b = bucket_from_env(env)
    prefix = (os.environ.get("OSS_KEY_PREFIX") or env.get("OSS_KEY_PREFIX") or "media").strip("/")

    def okey(rel: str) -> str:
        rel = rel.lstrip("/")
        return rel if rel.startswith(prefix + "/") else f"{prefix}/{rel}"

    data = json.loads(args.data.read_text(encoding="utf-8"))
    rows = data["items"]
    todo = [r for r in rows if not (r.get("subtitle_zh_rel") or "").strip()]
    if args.limit:
        todo = todo[: args.limit]
    log(f"todo {len(todo)}")
    done = 0
    for r in todo:
        vid = str(r.get("youtube_id") or "")
        en_rel = str(r.get("subtitle_en_rel") or "").lstrip("/")
        if not vid or not en_rel:
            log(f"skip {vid}: no en srt")
            continue
        try:
            en_text = b.get_object(okey(en_rel)).read().decode("utf-8", "ignore")
        except Exception as exc:  # noqa: BLE001
            log(f"skip {vid}: en srt unreadable {exc}")
            continue
        cues = parse_srt(en_text)
        if not cues:
            log(f"skip {vid}: empty en srt")
            continue
        zh_cues = translate_cues(cues, direction="en2zh", key=key, base=base, model=model, batch=args.batch)
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "zh.srt"
            write_srt(p, zh_cues)
            body = p.read_bytes()
        dst_rel = f"misc/word_clips/samples/{r.get('channel') or 'bob'}/{vid}.zh.srt"
        b.put_object(okey(dst_rel), body, headers={"Content-Type": "application/x-subrip"})
        r["subtitle_zh_rel"] = dst_rel
        done += 1
        log(f"[{done}/{len(todo)}] {vid} -> {dst_rel} ({len(body)}B)")
        args.data.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    log(f"finished {done}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
