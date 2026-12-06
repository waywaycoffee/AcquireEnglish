#!/usr/bin/env python3
"""Upload whitelist assets to OSS (V1.3: default **subs only**).

Uses services/api oss_storage. Prefer ECS, or a local machine with OSS_* set
(e.g. via tools/word_clips/tmp/oss_upload.env — never commit that file).

Examples:
  # Subtitles only (recommended)
  python tools/word_clips/upload_whitelist_oss.py \\
    --whitelist tools/word_clips/whitelists/reco50.json \\
    --local tools/word_clips/cache/samples --assets subs --skip-existing

  # Legacy full mirror (explicit)
  python tools/word_clips/upload_whitelist_oss.py \\
    --whitelist ... --assets video,subs --force
"""

from __future__ import annotations

import argparse
import json
import mimetypes
import os
import sys
from pathlib import Path

_REPO = Path(__file__).resolve().parents[2]
_API = _REPO / "services" / "api"


def _load_env_file(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--whitelist", type=Path, required=True)
    ap.add_argument("--local", type=Path, default=_REPO / "tools" / "word_clips" / "cache" / "samples")
    ap.add_argument("--rel-prefix", default="misc/word_clips/samples")
    ap.add_argument("--env-file", type=Path, default=_REPO / "tools" / "word_clips" / "tmp" / "oss_upload.env")
    ap.add_argument(
        "--assets",
        default="subs",
        help="Comma list: subs | video | covers | all (default: subs — V1.3)",
    )
    ap.add_argument("--skip-existing", action="store_true", default=True)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args(argv)

    asset_set = {x.strip().lower() for x in str(args.assets).split(",") if x.strip()}
    if "all" in asset_set:
        asset_set = {"subs", "video", "covers"}
    if not asset_set:
        asset_set = {"subs"}

    _load_env_file(args.env_file)
    # Keep temp cache off the repo if unset
    os.environ.setdefault(
        "MEDIA_CACHE_DIR",
        str(_REPO / "tools" / "word_clips" / "tmp" / "media_cache"),
    )
    os.environ.setdefault("OSS_KEEP_LOCAL_CACHE", "0")

    if str(_API) not in sys.path:
        sys.path.insert(0, str(_API))
    from app.services import oss_storage  # noqa: WPS433

    if not oss_storage.oss_configured():
        print("OSS not configured", file=sys.stderr)
        return 2

    rows = json.loads(args.whitelist.read_text(encoding="utf-8"))
    want = {(str(r["channel"]), str(r["id"])) for r in rows if r.get("channel") and r.get("id")}
    files: list[Path] = []
    for ch, vid in sorted(want):
        d = args.local / ch
        if "video" in asset_set:
            mp4 = d / f"{vid}.mp4"
            if mp4.is_file() and mp4.stat().st_size > 50_000:
                files.append(mp4)
        if "subs" in asset_set:
            for srt in sorted(d.glob(f"{vid}.en*.srt")):
                if srt.is_file() and srt.stat().st_size > 40:
                    files.append(srt)
            for srt in sorted(d.glob(f"{vid}.zh*.srt")):
                if srt.is_file() and srt.stat().st_size > 40:
                    files.append(srt)
        if "covers" in asset_set:
            for ext in (".jpg", ".jpeg", ".png", ".webp"):
                cover = d / f"{vid}{ext}"
                if cover.is_file() and cover.stat().st_size > 100:
                    files.append(cover)

    prefix = args.rel_prefix.strip().strip("/")
    uploaded = skipped = missing = errors = 0
    ready = set()
    for ch, vid in want:
        d = args.local / ch
        ok = False
        if "subs" in asset_set and list(d.glob(f"{vid}.en*.srt")):
            ok = True
        if "video" in asset_set and (d / f"{vid}.mp4").is_file():
            ok = True
        if "covers" in asset_set and any(
            (d / f"{vid}{ext}").is_file() for ext in (".jpg", ".jpeg", ".png", ".webp")
        ):
            ok = True
        if ok:
            ready.add((ch, vid))
        else:
            missing += 1
            print(f"missing local assets {ch}/{vid} (want {sorted(asset_set)})")

    print(
        f"whitelist={len(want)} assets={sorted(asset_set)} "
        f"local_ready={len(ready)} files={len(files)}",
        flush=True,
    )
    for i, path in enumerate(files, 1):
        rel_tail = path.relative_to(args.local).as_posix()
        rel = f"{prefix}/{rel_tail}"
        ctype = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        if path.suffix.lower() == ".mp4":
            ctype = "video/mp4"
        elif path.suffix.lower() == ".srt":
            ctype = "application/x-subrip"
        try:
            if args.skip_existing and not args.force and oss_storage.object_exists(rel):
                print(f"[{i}/{len(files)}] skip {rel}", flush=True)
                skipped += 1
                continue
            key = oss_storage.put_file(rel, path, content_type=ctype)
            print(f"[{i}/{len(files)}] ok {rel} → {key} size={path.stat().st_size}", flush=True)
            uploaded += 1
        except Exception as exc:  # noqa: BLE001
            print(f"[{i}/{len(files)}] ERR {rel}: {exc}", flush=True)
            errors += 1
    print(f"DONE uploaded={uploaded} skipped={skipped} missing={missing} errors={errors}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
