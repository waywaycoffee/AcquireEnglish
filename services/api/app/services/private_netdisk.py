"""Serve verified, owner-bound copies without publishing a netdisk series.

The migration installs the index atomically after verifying every object.
Entries map an import fingerprint to the SHA-256 of the original MP4.
Keep both the index and the objects outside public media namespaces.
"""

from __future__ import annotations

import hashlib
import json
import logging
import re
import time
from pathlib import Path

from app.config import settings
from app.models import UserLinkCourse
from app.services import oss_storage

logger = logging.getLogger(__name__)


def index_path() -> Path:
    root = Path(settings.media_cache_dir).expanduser().resolve().parent
    return root / ".private-netdisk" / "verified.json"


def import_fingerprint(row: UserLinkCourse) -> str:
    identity = [row.user_id, row.id, row.source, row.external_id, row.watch_url]
    encoded = json.dumps(identity, separators=(",", ":")).encode()
    return hashlib.sha256(encoded).hexdigest()


def object_key(row: UserLinkCourse, sha256: str) -> str:
    if not isinstance(sha256, str) or not re.fullmatch(r"[0-9a-f]{64}", sha256):
        raise ValueError("Invalid private video digest")
    return f"private/netdisk/v1/{import_fingerprint(row)}/{sha256}.mp4"


def playback_url(row: UserLinkCourse, *, expires: int) -> str | None:
    """Call only after checking the signed import ID and its owner."""
    if not oss_storage.oss_configured() or not str(row.source).endswith("_netdisk"):
        return None
    ttl = min(
        7200, int(settings.oss_signed_url_ttl_seconds or 7200), expires - int(time.time())
    )
    if ttl <= 0:
        return None
    try:
        index = json.loads(index_path().read_text(encoding="utf-8"))
        if not isinstance(index, dict):
            raise ValueError("Invalid private video index")
        digest = index.get(import_fingerprint(row))
        if digest is None:
            return None
        key = object_key(row, digest)
    except FileNotFoundError:
        return None
    except (OSError, ValueError):
        logger.warning("Private video index unavailable, keeping netdisk playback")
        return None
    # Never use the public media base, even if other media is public.
    return oss_storage._public_bucket().sign_url(
        "GET", key, ttl, params={"response-content-disposition": "inline"}, slash_safe=True
    )
