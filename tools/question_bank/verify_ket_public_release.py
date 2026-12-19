#!/usr/bin/env python3
"""Independently verify a published KET page set over the public CDN.

The script compares every published JPG byte-for-byte with a local staging
hash and performs an audio Range request for each paper-level MP3. It does
not use ECS credentials, signed URLs, SQLite, or private OSS endpoints.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import time
import urllib.request
from pathlib import Path

PUBLIC_BASE = (
    "https://acquireenglish.curlhairai.com/"
    "api/content/media/oss/exam/cambridge/papers/v1/"
)


def get(url: str, headers: dict[str, str] | None = None) -> tuple[int, dict[str, str], bytes]:
    last_error: Exception | None = None
    request_headers = headers or {"User-Agent": "ae-ket-public-readback/1.0"}
    for attempt in range(1, 6):
        try:
            request = urllib.request.Request(url, headers=request_headers)
            with urllib.request.urlopen(request, timeout=180) as response:
                return response.status, dict(response.headers), response.read()
        except Exception as exc:  # transient CDN/TLS errors are retried with backoff
            last_error = exc
            if attempt == 5:
                break
            time.sleep(min(30, 3 * attempt))
    assert last_error is not None
    raise last_error


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--set-id", required=True)
    parser.add_argument("--expected-index-sha256", required=True)
    parser.add_argument("--staging-dir", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--expected-images", type=int, default=26)
    parser.add_argument("--expected-audio", type=int, default=5)
    args = parser.parse_args()

    staging = Path(args.staging_dir).resolve()
    status, headers, body = get(PUBLIC_BASE + "ket.json")
    assert status == 200, status
    index_sha = hashlib.sha256(body).hexdigest()
    assert index_sha == args.expected_index_sha256, (index_sha, args.expected_index_sha256)

    index = json.loads(body)
    ids = [item["id"] for item in index["sets"]]
    assert args.set_id in ids, ids
    remote = next(item for item in index["sets"] if item["id"] == args.set_id)

    image_names: list[str] = []
    for paper in remote["papers"]:
        for section in paper["sections"]:
            image_names.extend(section["pages"])
        image_names.extend(paper.get("script", []))
    image_names = sorted(set(image_names))
    assert len(image_names) == args.expected_images, len(image_names)

    images = []
    for name in image_names:
        image_status, image_headers, data = get(PUBLIC_BASE + name)
        assert image_status == 200, (name, image_status)
        assert image_headers.get("Content-Type", "").startswith("image/jpeg"), name
        digest = hashlib.sha256(data).hexdigest()
        local_path = staging / name
        local_digest = hashlib.sha256(local_path.read_bytes()).hexdigest()
        assert digest == name[:-4] == local_digest, name
        images.append({
            "name": name,
            "status": image_status,
            "bytes": len(data),
            "content_type": image_headers.get("Content-Type"),
        })

    audio_names: list[str] = []
    for paper in remote["papers"]:
        audio_names.extend(paper.get("audio", []))
    audio_names = list(dict.fromkeys(audio_names))
    assert len(audio_names) == args.expected_audio, len(audio_names)

    audio = []
    for name in audio_names:
        audio_status, audio_headers, data = get(
            PUBLIC_BASE + name,
            {"Range": "bytes=0-1023", "User-Agent": "ae-ket-public-readback/1.0"},
        )
        assert audio_status == 206, (name, audio_status)
        assert audio_headers.get("Content-Type", "").startswith("audio/mpeg"), name
        assert len(data) == 1024, (name, len(data))
        audio.append({
            "name": name,
            "status": audio_status,
            "bytes": len(data),
            "content_type": audio_headers.get("Content-Type"),
            "content_range": audio_headers.get("Content-Range"),
        })

    result = {
        "ok": True,
        "set_id": args.set_id,
        "index_status": status,
        "index_sha256": index_sha,
        "set_ids": ids,
        "images_checked": len(images),
        "audio_range_checked": len(audio),
        "images": images,
        "audio": audio,
    }
    output = Path(args.output)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({
        key: value for key, value in result.items()
        if key not in ("images", "audio")
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
