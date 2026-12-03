#!/usr/bin/env python3
"""Upload local word_clips sample tree to OSS via services/api oss_storage.

Intended to run on a machine with OSS_* in services/api/.env (usually ECS):

  cd /opt/acquireenglish/services/api
  .venv/bin/python /path/to/upload_samples_oss.py \\
    --local /path/to/cache/samples \\
    --rel-prefix misc/word_clips/samples

Skips existing OSS objects when --skip-existing (HEAD/list check via get
size if available; otherwise re-uploads).
"""

from __future__ import annotations

import argparse
import mimetypes
import sys
from pathlib import Path

_REPO_API = Path(__file__).resolve().parents[2] / "services" / "api"
if str(_REPO_API) not in sys.path:
    sys.path.insert(0, str(_REPO_API))

_VIDEO_EXT = {".mp4", ".mkv", ".webm", ".m4v", ".mov"}
_SUB_EXT = {".srt", ".vtt"}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--local", type=Path, required=True, help="Local samples root (bob/, volka/)")
    ap.add_argument("--rel-prefix", default="misc/word_clips/samples")
    ap.add_argument("--skip-existing", action="store_true", default=True)
    ap.add_argument("--force", action="store_true", help="Re-upload even if present")
    ap.add_argument(
        "--ext",
        default="mp4,srt,vtt,mkv,webm",
        help="Comma list of extensions to upload",
    )
    args = ap.parse_args(argv)

    from app.services import content_media, oss_storage

    if not oss_storage.oss_configured():
        print("OSS not configured (check OSS_* in services/api/.env)", file=sys.stderr)
        return 2
    if not args.local.is_dir():
        print(f"not a directory: {args.local}", file=sys.stderr)
        return 2

    allow = {f".{e.strip().lstrip('.').lower()}" for e in args.ext.split(",") if e.strip()}
    prefix = args.rel_prefix.strip().strip("/")
    uploaded = 0
    skipped = 0
    errors = 0

    files = sorted(
        f
        for f in args.local.rglob("*")
        if f.is_file() and f.suffix.lower() in allow
    )
    for path in files:
        rel_tail = path.relative_to(args.local).as_posix()
        rel = f"{prefix}/{rel_tail}"
        ctype = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        if path.suffix.lower() in _VIDEO_EXT:
            ctype = "video/mp4" if path.suffix.lower() == ".mp4" else ctype
        if path.suffix.lower() in _SUB_EXT:
            ctype = "application/x-subrip" if path.suffix.lower() == ".srt" else "text/vtt"

        if args.skip_existing and not args.force:
            try:
                if oss_storage.object_exists(rel):
                    print(f"skip existing {rel}")
                    skipped += 1
                    continue
            except Exception:  # noqa: BLE001
                pass

        try:
            cache = content_media.media_cache_root() / rel
            cache.parent.mkdir(parents=True, exist_ok=True)
            if not cache.exists() or cache.stat().st_size != path.stat().st_size:
                cache.write_bytes(path.read_bytes())
            key = oss_storage.put_file(rel, path, content_type=ctype)
            url = oss_storage.public_url_for_relative(rel)
            print(f"ok {rel} → {key} url={url}")
            uploaded += 1
        except Exception as exc:  # noqa: BLE001
            print(f"ERROR {rel}: {exc}", file=sys.stderr)
            errors += 1

    print(f"uploaded={uploaded} skipped={skipped} errors={errors}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
