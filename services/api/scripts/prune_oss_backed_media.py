#!/usr/bin/env python3
"""Remove large ECS blobs only after the same object exists on OSS.

Metadata, manifests, subtitles and job databases always remain on ECS. The
command is a dry-run unless ``--execute`` is supplied.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from app.services import oss_storage  # noqa: E402
from app.services.content_media import media_cache_root  # noqa: E402

_PREFIXES = ("reading/tts/", "reading/k12/", "exam/")
_LARGE_EXTENSIONS = {
    ".aac", ".epub", ".m4a", ".m4v", ".mov", ".mp3", ".mp4",
    ".ogg", ".opus", ".pdf", ".wav", ".webm",
}


def candidates(root: Path):
    for path in root.rglob("*"):
        if not path.is_file() or path.suffix.lower() not in _LARGE_EXTENSIONS:
            continue
        relative = path.relative_to(root).as_posix()
        if relative.startswith(_PREFIXES):
            yield path, relative


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true")
    args = parser.parse_args()
    if not oss_storage.oss_configured():
        print("OSS is not configured", file=sys.stderr)
        return 2

    root = media_cache_root().resolve()
    checked = removed = missing = bytes_freed = 0
    for path, relative in candidates(root):
        checked += 1
        size = path.stat().st_size
        if not oss_storage.object_exists(relative):
            missing += 1
            print(f"KEEP missing-on-oss {relative}")
            continue
        if args.execute:
            path.unlink(missing_ok=True)
            removed += 1
            bytes_freed += size
        elif checked <= 20 or checked % 500 == 0:
            print(f"WOULD_REMOVE {relative} ({size} bytes)")
    print(
        f"DONE checked={checked} removed={removed} missing={missing} "
        f"bytes_freed={bytes_freed} execute={args.execute}"
    )
    return 1 if missing else 0


if __name__ == "__main__":
    raise SystemExit(main())
