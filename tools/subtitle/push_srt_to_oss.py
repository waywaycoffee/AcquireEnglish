"""Stage generated subtitles for upload, then push them to OSS.

Two modes, run on two machines:

  # 1) GPU workstation: build a tree mirroring media rel paths
  python tools/subtitle/push_srt_to_oss.py --mode stage \
    --manifest tools/subtitle/cache/missing_subs/manifest.jsonl

  # 2) copy the tree to ECS, then push into OSS there
  scp -r tools/subtitle/cache/push_tree/* acquireenglish:/opt/acquireenglish/services/api/media/
  scp tools/subtitle/cache/push_tree/rels.txt acquireenglish:/tmp/srt_rels.txt
  ssh acquireenglish "cd /opt/acquireenglish/services/api && .venv/bin/python \
    /opt/acquireenglish/tools/subtitle/push_srt_to_oss.py --mode push --rels-file /tmp/srt_rels.txt"

The push step uses the API's own ``oss_storage.put_file`` so keys, prefixes and
content types match what the service expects.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
STAGE = REPO / "tools" / "subtitle" / "cache" / "push_tree"
MEDIA_ROOT = Path("/opt/acquireenglish/services/api/media")


def stage(manifest: Path, since: str | None) -> int:
    rows = []
    for line in manifest.read_text("utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        row = json.loads(line)
        if since and row.get("finished_at", "") < since:
            continue
        rows.append(row)
    latest: dict[str, dict] = {}
    for row in rows:
        latest[row["id"]] = row

    STAGE.mkdir(parents=True, exist_ok=True)
    rels: list[str] = []
    copied = 0
    for row in latest.values():
        for path_key, rel_key in (("en_file", "en_rel"), ("zh_file", "zh_rel")):
            src = row.get(path_key)
            rel = row.get(rel_key)
            if not src or not rel:
                continue
            src_path = Path(src)
            if not src_path.is_file():
                print(f"跳过（文件缺失）{src_path}")
                continue
            dest = STAGE / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_path, dest)
            rels.append(rel)
            copied += 1
    rels_file = STAGE / "rels.txt"
    rels_file.write_text("\n".join(rels) + "\n", encoding="utf-8")
    print(f"已暂存 {copied} 个字幕文件、{len(latest)} 条视频，清单 {rels_file}")
    return 0


def push(rels_file: Path, media_root: Path) -> int:
    sys.path.insert(0, str(REPO / "services" / "api"))
    from app.services import oss_storage

    if not oss_storage.oss_configured():
        print("OSS 未配置，无法上传")
        return 2

    rels = [line.strip() for line in rels_file.read_text("utf-8").splitlines() if line.strip()]
    ok = miss = 0
    for rel in rels:
        local = media_root / rel
        if not local.is_file():
            print(f"缺失本地文件 {local}")
            miss += 1
            continue
        try:
            url = oss_storage.put_file(rel, local, content_type="text/plain; charset=utf-8")
            print(f"上传 {rel} → {url}")
            ok += 1
        except Exception as exc:
            print(f"上传失败 {rel}: {exc}")
            miss += 1
    print(f"完成：成功 {ok}，失败 {miss}")
    return 0 if miss == 0 else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["stage", "push"], required=True)
    ap.add_argument(
        "--manifest",
        type=Path,
        default=REPO / "tools/subtitle/cache/missing_subs/manifest.jsonl",
    )
    ap.add_argument("--since", default=None, help="只处理该时间之后完成的条目（ISO 前缀）")
    ap.add_argument("--rels-file", type=Path, default=STAGE / "rels.txt")
    ap.add_argument("--media-root", type=Path, default=MEDIA_ROOT)
    args = ap.parse_args()
    if args.mode == "stage":
        return stage(args.manifest, args.since)
    return push(args.rels_file, args.media_root)


if __name__ == "__main__":
    raise SystemExit(main())
