"""Print signed OSS URLs for a JSON list of media rel paths (runs on ECS).

The public ``/api/content/media/oss-redirect`` endpoint only whitelists a few
prefixes, so batch jobs ask the API box directly:

  echo '["reading/see_talk/001/video.mp4"]' | \
    /opt/acquireenglish/services/api/.venv/bin/python \
    /opt/acquireenglish/tools/subtitle/sign_oss_urls.py
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

API_ROOT = Path("/opt/acquireenglish/services/api")
if not API_ROOT.is_dir():
    API_ROOT = Path(__file__).resolve().parents[2] / "services" / "api"


def load_env(path: Path) -> None:
    if not path.is_file():
        return
    for line in path.read_text("utf-8", errors="ignore").splitlines():
        raw = line.strip()
        if not raw or raw.startswith("#") or "=" not in raw:
            continue
        key, value = raw.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


load_env(API_ROOT / ".env")
sys.path.insert(0, str(API_ROOT))

from app.services import oss_storage  # noqa: E402


def main() -> int:
    rels = json.load(sys.stdin)
    out = {}
    for rel in rels:
        try:
            out[rel] = oss_storage.public_url_for_relative(rel)
        except Exception as exc:
            out[rel] = None
            print(f"[sign] {rel}: {exc}", file=sys.stderr)
    json.dump(out, sys.stdout)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
