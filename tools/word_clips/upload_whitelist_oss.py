#!/usr/bin/env python3
"""Upload only whitelist video IDs (mp4 + en*.srt) to OSS.

Uses services/api oss_storage. Prefer ECS, or a local machine with OSS_* set
(e.g. via tools/word_clips/tmp/oss_upload.env — never commit that file).

Example:
  python tools/word_clips/upload_whitelist_oss.py \\
    --whitelist tools/word_clips/tmp/yt_en_srt_whitelist_corpus100.json \\
    --local tools/word_clips/cache/samples --skip-existing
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
    ap.add_argument("--skip-existing", action="store_true", default=True)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args(argv)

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
        mp4 = d / f"{vid}.mp4"
        if mp4.is_file() and mp4.stat().st_size > 50_000:
            files.append(mp4)
        for srt in sorted(d.glob(f"{vid}.en*.srt")):
            if srt.is_file() and srt.stat().st_size > 40:
                files.append(srt)

    prefix = args.rel_prefix.strip().strip("/")
    uploaded = skipped = missing = errors = 0
    present_ids = {(p.parent.name, p.stem.split(".")[0]) for p in files}
    # stem for foo.en.srt is foo.en — normalize
    ready = set()
    for ch, vid in want:
        mp4 = args.local / ch / f"{vid}.mp4"
        ens = list((args.local / ch).glob(f"{vid}.en*.srt"))
        if mp4.is_file() and ens:
            ready.add((ch, vid))
        else:
            missing += 1
            print(f"missing local {ch}/{vid}")

    print(f"whitelist={len(want)} local_ready={len(ready)} files={len(files)}", flush=True)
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
